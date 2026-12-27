package router

// Every characteristics template through the real API, one parameterised test
// (make templates-functional; docs/plans/product-templates/README.md). The
// templates come from the embedded JSON files, nothing is listed by hand. For
// each: the template the form loads matches its file and the dictionary;
// required fields only are enough and each one is needed; wrong values,
// conditions and units are refused; SA creates, MRX edits, the card is saved,
// opened again and moved to another category and back; every catalogue filter
// finds it by its value (in every unit of a number) and the facets count it
// (templates_filters_integration_test.go); a supplier's request is
// approved by MRX and its offer published; the public card shows the values in
// Russian and Kazakh. TEMPLATE_REPORT writes the table of results,
// TEMPLATE_CASES the cases the browser hints must agree with
// (frontend/src/lib/characteristics-templates.test.ts).

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"maps"
	"os"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"testing"

	"github.com/qurylys/qurylys/backend/internal/products"
	"github.com/qurylys/qurylys/backend/internal/templates"
)

type templateFile struct {
	Code         string
	PDFNo        int    `json:"pdf_no"`
	NameRU       string `json:"name_ru"`
	NameKK       string `json:"name_kk"`
	Categories   []string
	Units        []string
	GTINOptional bool `json:"gtin_optional"`
	// Above: categories of the included base sets; the template's stand under them.
	Above      []string
	Attributes []templateFileField
	Omitted    []struct{ Source string }
}

type templateFileField struct {
	Attribute string
	Required  bool
	Source    string
	ShowIf    *templates.Condition
}

// templateFiles are the templates of the files, base sets expanded (templates.Parse).
func templateFiles(t *testing.T) []templateFile {
	t.Helper()
	set, problems, err := templates.Parse(templates.Files())
	if err != nil || len(problems) > 0 {
		t.Fatalf("templates: %v %v", err, problems)
	}
	var out []templateFile
	for _, ft := range set.Templates() {
		f := templateFile{Code: ft.Code, PDFNo: ft.PDFNo, NameRU: ft.NameRU, NameKK: ft.NameKK, Categories: ft.Categories, Units: ft.Units, GTINOptional: ft.GTINOptional}
		for _, b := range ft.Bases {
			f.Above = append(f.Above, set.BaseCategory(b))
		}
		for _, a := range ft.Attributes {
			f.Attributes = append(f.Attributes, templateFileField{a.Attribute, a.Required, a.Source, a.ShowIf})
		}
		for _, o := range ft.Omitted {
			f.Omitted = append(f.Omitted, struct{ Source string }{o.Source})
		}
		out = append(out, f)
	}
	return out
}

// dictionary is attributes.json with the unit symbols of units.json.
func dictionary(t *testing.T) map[string]templates.Attribute {
	t.Helper()
	set, _, err := templates.Parse(templates.Files())
	must(err)
	out := map[string]templates.Attribute{}
	for _, a := range set.Attributes() {
		out[a.Code] = a
	}
	return out
}

// everyTemplate loads all templates into categories named as their files say;
// the test data is removed afterwards.
func everyTemplate(t *testing.T) []templateFile {
	t.Helper()
	pilotCategories(t)
	files := templateFiles(t)
	templateCategories(t, files)
	siteTree(t)
	importTemplates(t, templates.Files(), templates.Options{Apply: true, AllowDraft: true})
	keepCatalog(t)
	hideRealCards(t)
	return files
}

// templateCategories creates the categories the templates name; those of a
// template with a base set stand under the category of the set, as on the site.
func templateCategories(t *testing.T, files []templateFile) {
	t.Helper()
	for _, f := range files {
		var parent sql.NullInt64
		for _, above := range f.Above {
			_, err := testDB.Exec(`INSERT INTO categories (slug, name_kk, name_ru) VALUES ($1, 'ТЕСТ шаблоны', 'ТЕСТ шаблоны') ON CONFLICT (slug) DO NOTHING`, above)
			must(err)
			must(testDB.QueryRow(`SELECT id FROM categories WHERE slug = $1`, above).Scan(&parent))
		}
		for _, slug := range f.Categories {
			_, err := testDB.Exec(`INSERT INTO categories (slug, name_kk, name_ru, parent_id) VALUES ($1, 'ТЕСТ шаблоны', 'ТЕСТ шаблоны', $2) ON CONFLICT (slug) DO NOTHING`, slug, parent)
			must(err)
		}
	}
}

// sample is a valid value of a field.
func sample(f templates.Attribute) string {
	num := func() string {
		if f.Min != "" {
			if x, _ := strconv.ParseFloat(f.Min, 64); x > 0 || f.Type != templates.TypeGroups {
				return f.Min
			}
		}
		if f.Max != "" {
			if x, _ := strconv.ParseFloat(f.Max, 64); x < 1 {
				return f.Max
			}
		}
		return "1"
	}
	switch f.Type {
	case templates.TypeEnum:
		return f.Options[0].Code
	case templates.TypeMultiEnum: // several values, written in another order
		if len(f.Options) > 1 {
			return f.Options[1].Code + "," + f.Options[0].Code
		}
		return f.Options[0].Code
	case templates.TypeBoolean:
		return "true"
	case templates.TypeText:
		return "ТЕСТ"
	case templates.TypeGroups:
		return "3×" + num()
	}
	return num()
}

type wrong struct{ value, reason string }

// wrongValues are values of a field the server must refuse, with the reason.
func wrongValues(f templates.Attribute) []wrong {
	shift := func(s string, d float64) string {
		x, _ := strconv.ParseFloat(s, 64)
		return strconv.FormatFloat(x+d, 'f', -1, 64)
	}
	var out []wrong
	switch f.Type {
	case templates.TypeEnum:
		return []wrong{{"нет-такого-значения", templates.ReasonOption}}
	case templates.TypeMultiEnum:
		return []wrong{{f.Options[0].Code + ",нет-такого-значения", templates.ReasonOption}, {f.Options[0].Code + ",", templates.ReasonOption}}
	case templates.TypeBoolean:
		return []wrong{{"может быть", templates.ReasonNotBoolean}}
	case templates.TypeText:
		return []wrong{{strings.Repeat("я", 201), templates.ReasonText}}
	case templates.TypeGroups:
		out = append(out, wrong{"три жилы", templates.ReasonGroups})
		if f.Max != "" {
			out = append(out, wrong{"1×" + shift(f.Max, 1), templates.ReasonRange})
		}
		return out
	case templates.TypeInteger:
		out = append(out, wrong{"1,5", templates.ReasonNotInteger})
	}
	out = append(out, wrong{"много", templates.ReasonNotNumber})
	if f.Max != "" {
		out = append(out, wrong{shift(f.Max, 1), templates.ReasonRange})
	}
	if f.Min != "" {
		out = append(out, wrong{shift(f.Min, -1), templates.ReasonRange})
	}
	return out
}

// fill gives the values of the visible fields: required ones only or all;
// fixed values win ("" leaves a field out).
func fill(tp templates.Template, all bool, fixed map[string]string) map[string]string {
	v := map[string]string{}
	for _, f := range tp.Attributes {
		if f.ShowIf != nil && !slices.Contains(f.ShowIf.In, v[f.ShowIf.Attribute]) {
			continue
		}
		if x, ok := fixed[f.Code]; ok {
			if x != "" {
				v[f.Code] = x
			}
			continue
		}
		if all || f.Required {
			v[f.Code] = sample(f.Attribute)
		}
	}
	return v
}

// reveal sets the controlling fields so that a field is shown.
func reveal(tp templates.Template, code string, fixed map[string]string) map[string]string {
	for _, f := range tp.Attributes {
		if f.Code == code && f.ShowIf != nil {
			fixed[f.ShowIf.Attribute] = f.ShowIf.In[0]
			reveal(tp, f.ShowIf.Attribute, fixed)
		}
	}
	return fixed
}

func reasons(errs []templates.FieldError) map[string]string {
	out := map[string]string{}
	for _, e := range errs {
		out[e.Code] = e.Reason
	}
	return out
}

func asM(v map[string]string) m {
	out := m{}
	for k, x := range v {
		out[k] = x
	}
	return out
}

type templateRow struct {
	PDF                                        int
	Code, Name                                 string
	Categories, Fields, Required, Optional     int
	Conditional, PDFFields, Units, Checks      int
	Load, Create, Edit, Saved, Switch, Filters string
	Request                                    string
	Ran                                        bool
	Errors                                     []string
}

// templateCase is what the browser hint must say for the same values.
type templateCase struct {
	Values map[string]string `json:"values"`
	Errors map[string]string `json:"errors"`
}

type templateCases struct {
	Code     string          `json:"code"`
	Template json.RawMessage `json:"template"`
	Cases    []templateCase  `json:"cases"`
}

func TestEveryTemplateFlow(t *testing.T) {
	files := everyTemplate(t)
	dict := dictionary(t)
	sa := newSA(t)
	mrx := newMRX(t)
	for _, c := range []*client{sa, mrx} {
		_, err := testDB.Exec(`INSERT INTO platform_permissions (user_id, permission) VALUES ($1, 'catalog.moderate')`, c.me().ID)
		must(err)
	}
	owner, company := verifiedSupplier(t)
	resetLimits := func() {
		_, err := testDB.Exec(`DELETE FROM rate_limits`)
		must(err)
	}

	// Powers: only the catalogue permission writes cards, not the SA role or a supplier.
	plainSA := newSA(t)
	for who, c := range map[string]*client{"SA without the permission": plainSA, "supplier": owner} {
		if w := c.send(c.request("POST", "/admin/products", m{})); w.Code != 403 {
			t.Errorf("%s writes cards: %d", who, w.Code)
		}
	}

	type loaded struct {
		raw json.RawMessage
		tp  templates.Template
	}
	cache := map[string]loaded{}
	load := func(c *client, f templateFile) loaded {
		if l, ok := cache[f.Code]; ok {
			return l
		}
		var raw json.RawMessage
		c.do("GET", fmt.Sprintf("/categories/%d/template", categoryID(f.Categories[0])), nil, 200, "", &raw)
		var tp templates.Template
		must(json.Unmarshal(raw, &tp))
		cache[f.Code] = loaded{raw, tp}
		return cache[f.Code]
	}

	var (
		mu    sync.Mutex
		rows  []*templateRow
		cases []templateCases
	)
	parent := t
	for i, f := range files {
		for _, c := range []*client{sa, mrx, owner} {
			c.t = parent
		}
		row := &templateRow{PDF: f.PDFNo, Code: f.Code, Name: f.NameRU, Categories: len(f.Categories), Fields: len(f.Attributes), Units: len(f.Units)}
		sources := map[string]bool{}
		for _, a := range f.Attributes {
			sources[a.Source] = true
			if a.ShowIf != nil {
				row.Conditional++
			}
			if a.Required {
				row.Required++
			} else {
				row.Optional++
			}
		}
		row.PDFFields = len(sources) + len(f.Omitted)
		mu.Lock()
		rows = append(rows, row)
		mu.Unlock()
		step := "загрузка"
		ok := t.Run(f.Code, func(t *testing.T) {
			row.Ran = true
			resetLimits()
			for _, c := range []*client{sa, mrx, owner} {
				c.t = t
			}
			bad := func(format string, args ...any) {
				t.Helper()
				msg := fmt.Sprintf(format, args...)
				row.Errors = append(row.Errors, msg)
				t.Error(msg)
			}
			check := func() { row.Checks++ }

			// 1. The template the form loads: the file and the dictionary, in both languages.
			l := load(sa, f)
			tp := l.tp
			got := []string{}
			for _, a := range tp.Attributes {
				got = append(got, a.Code)
			}
			want := []string{}
			for _, a := range f.Attributes {
				want = append(want, a.Attribute)
			}
			check()
			if !slices.Equal(got, want) || !slices.Equal(tp.Units, f.Units) || tp.GTINOptional != f.GTINOptional || tp.Code != f.Code {
				bad("шаблон не совпадает с файлом: %v %v", got, tp.Units)
				return
			}
			if tp.NameKK == "" || tp.NameRU == "" {
				bad("нет названия шаблона KK/RU")
			}
			for j, a := range tp.Attributes {
				fa, d := f.Attributes[j], dict[a.Code]
				check()
				if a.Required != fa.Required || !equalCondition(a.ShowIf, fa.ShowIf) || a.Type != d.Type {
					bad("%s: обязательность, условие или тип не как в файле", a.Code)
				}
				if a.NameKK == "" || a.NameRU == "" || (a.UnitKK == "") != (a.UnitRU == "") {
					bad("%s: нет названия или единицы KK/RU", a.Code)
				}
				var codes []string
				for _, o := range a.Options {
					codes = append(codes, o.Code)
					if o.NameKK == "" || o.NameRU == "" {
						bad("%s=%s: нет значения KK/RU", a.Code, o.Code)
					}
				}
				var dcodes []string
				for _, o := range d.Options {
					dcodes = append(dcodes, o.Code)
				}
				if !slices.Equal(codes, dcodes) {
					bad("%s: список значений не как в attributes.json", a.Code)
				}
			}
			for _, slug := range f.Categories[1:] {
				var other templates.Template
				sa.do("GET", fmt.Sprintf("/categories/%d/template", categoryID(slug)), nil, 200, "", &other)
				check()
				if other.Code != f.Code {
					bad("категория %s получает шаблон %s", slug, other.Code)
				}
			}
			row.Load = "да"
			cs := templateCases{Code: f.Code, Template: l.raw}
			// expect sends values that must be refused and compares the reasons with the template check.
			expect := func(values map[string]string, field, reason string, browser bool) {
				t.Helper()
				check()
				_, errs := templates.Check(tp, values)
				want := reasons(errs)
				if want[field] != reason {
					bad("%s: проверка шаблона даёт %v, ожидалось %s", field, want, reason)
					return
				}
				got := sa.refused("POST", "/admin/products", card(f, tp, values))
				if !maps.Equal(got, want) {
					bad("%s: сервер ответил %v, ожидалось %v", field, got, want)
				}
				if browser {
					cs.Cases = append(cs.Cases, templateCase{values, want})
				}
			}

			// 2. Refusals: a missing required field, wrong values, conditions, a foreign unit.
			step = "отклонение"
			minimal := fill(tp, false, nil)
			cs.Cases = append(cs.Cases, templateCase{minimal, map[string]string{}})
			for _, a := range tp.Attributes {
				if _, shown := minimal[a.Code]; shown && a.Required {
					expect(without(minimal, a.Code), a.Code, templates.ReasonRequired, true)
				}
			}
			for _, a := range tp.Attributes {
				fixed := reveal(tp, a.Code, map[string]string{})
				for _, w := range wrongValues(a.Attribute) {
					fixed[a.Code] = w.value
					// Lists and yes/no are chosen in the browser, never typed.
					browser := a.Type != templates.TypeEnum && a.Type != templates.TypeMultiEnum && a.Type != templates.TypeBoolean
					expect(fill(tp, false, fixed), a.Code, w.reason, browser)
				}
				if a.ShowIf == nil {
					continue
				}
				// Conditionally required: shown, it is needed; hidden, it may not be sent.
				if a.Required {
					expect(fill(tp, false, reveal(tp, a.Code, map[string]string{a.Code: ""})), a.Code, templates.ReasonRequired, true)
				}
				for _, o := range controller(tp, a.ShowIf.Attribute).Options {
					if !slices.Contains(a.ShowIf.In, o.Code) {
						v := fill(tp, false, reveal(tp, a.ShowIf.Attribute, map[string]string{a.ShowIf.Attribute: o.Code}))
						v[a.Code] = sample(a.Attribute)
						expect(v, a.Code, templates.ReasonNotApplicable, false)
						break
					}
				}
			}
			for _, u := range products.Units {
				if !slices.Contains(tp.Units, u) {
					check()
					sa.do("POST", "/admin/products", with(card(f, tp, minimal), "unit", u), 400, "unit_not_allowed", nil)
					break
				}
			}
			if !f.GTINOptional {
				check()
				sa.do("POST", "/admin/products", with(card(f, tp, minimal), "gtin", nil, "no_gtin_reason", "ТЕСТ: товар без штрихкода"), 400, "gtin_required", nil)
			}

			// 3. SA creates with required fields only, in every allowed unit.
			step = "создание"
			var created struct{ ID int64 }
			sa.do("POST", "/admin/products", card(f, tp, minimal), 201, "", &created)
			check()
			clean, _ := templates.Check(tp, minimal)
			if c := sa.formCard(created.ID); !maps.Equal(c.Characteristics, clean) || c.Unit != tp.Units[0] || len(c.Attributes) != len(clean) {
				bad("созданная карточка: %v, ожидалось %v", c.Characteristics, clean)
			}
			// Every chosen option of a list is a row (Catalog 2.0), several for multi_enum.
			options := 0
			for _, a := range tp.Attributes {
				if v := clean[a.Code]; v != "" && (a.Type == templates.TypeEnum || a.Type == templates.TypeMultiEnum) {
					options += len(strings.Split(v, ","))
				}
			}
			var rows int
			must(testDB.QueryRow(`SELECT count(*) FROM product_attribute_options WHERE product_id = $1`, created.ID).Scan(&rows))
			if rows != options {
				bad("строк выбранных значений %d, ожидалось %d", rows, options)
			}
			for _, u := range tp.Units[1:] {
				check()
				sa.do("POST", "/admin/products", with(card(f, tp, minimal), "unit", u), 201, "", nil)
			}
			if f.GTINOptional {
				check()
				sa.do("POST", "/admin/products", with(card(f, tp, minimal), "gtin", nil, "no_gtin_reason", "ТЕСТ: товар без штрихкода"), 201, "", nil)
			}
			row.Create = "да"

			// 4. MRX edits: every field, then back to the required ones; opened again each time.
			step = "редактирование"
			url := fmt.Sprintf("/admin/products/%d", created.ID)
			full := fill(tp, true, nil)
			edit := func(c *client, values map[string]string, kv ...any) {
				t.Helper()
				v := c.formCard(created.ID)
				c.do("PUT", url, cardEdit(v.cardDTO, "ТЕСТ правка", append([]any{"name_kk", "Тест тауар", "characteristics", asM(values)}, kv...)...), 204, "", nil)
			}
			for _, values := range []map[string]string{full, minimal, full} {
				edit(mrx, values)
				check()
				want, _ := templates.Check(tp, values)
				if c := mrx.formCard(created.ID); !maps.Equal(c.Characteristics, want) {
					bad("после правки: %v, ожидалось %v", c.Characteristics, want)
				}
			}
			row.Edit = "да"

			// 5. Saved and shown: the public card in Russian and Kazakh.
			step = "сохранение"
			wantFull, _ := templates.Check(tp, full)
			var pub struct{ Attributes []templates.Shown }
			get(t, fmt.Sprintf("/api/v1/products/%d", created.ID), 200, &pub)
			check()
			if len(pub.Attributes) != len(wantFull) {
				bad("публичная карточка: %d характеристик из %d", len(pub.Attributes), len(wantFull))
			}
			for _, a := range pub.Attributes {
				if a.NameKK == "" || a.NameRU == "" || a.ValueKK == "" || a.ValueRU == "" {
					bad("публичная карточка: %s без текста KK/RU", a.Key)
				}
			}
			row.Saved = "да"

			// 6. Another category and back: the old values do not fit, the new ones do.
			step = "смена категории"
			next := files[(i+1)%len(files)]
			ntp := load(sa, next).tp
			move := func(to templateFile, tp templates.Template, values map[string]string) m {
				v := mrx.formCard(created.ID)
				return cardEdit(v.cardDTO, "ТЕСТ категория", "name_kk", "Тест тауар", "category_id", categoryID(to.Categories[0]),
					"unit", tp.Units[0], "characteristics", asM(values))
			}
			check()
			if _, errs := templates.Check(ntp, full); len(errs) > 0 {
				if got := mrx.refused("PUT", url, move(next, ntp, full)); !maps.Equal(got, reasons(errs)) {
					bad("смена категории со старыми значениями: %v, ожидалось %v", got, reasons(errs))
				}
			}
			nmin := fill(ntp, false, nil)
			mrx.do("PUT", url, move(next, ntp, nmin), 204, "", nil)
			nclean, _ := templates.Check(ntp, nmin)
			if c := mrx.formCard(created.ID); !maps.Equal(c.Characteristics, nclean) || c.CategoryID != categoryID(next.Categories[0]) {
				bad("после смены категории: %v", c.Characteristics)
			}
			mrx.do("PUT", url, move(f, tp, full), 204, "", nil)
			check()
			if c := mrx.formCard(created.ID); !maps.Equal(c.Characteristics, wantFull) {
				bad("после возврата: %v", c.Characteristics)
			}
			row.Switch = "да"

			// 7. Every filter of the template finds the card by its value, a
			// different value leaves it out, the facets count it; a number
			// gives the same in another unit of its quantity (README, section 9.10).
			step = "фильтры"
			filterCard(t, f, tp, created.ID, wantFull, bad, check)
			row.Filters = "да"

			// 8. A supplier's request with required fields only: MRX approves, the offer is published.
			step = "заявка и предложение"
			r := with(cardFields(t), "category_id", categoryID(f.Categories[0]), "unit", tp.Units[0], "characteristics", asM(minimal))
			id := owner.newRequest(company, r)
			owner.do("POST", fmt.Sprintf("%s/%d/submit", cr(company), id), nil, 204, "", nil)
			mrx.confirm(id, 1, 204, "")
			mrx.moderate(id, 1, "approve", "", 204, "")
			var req reqDTO
			owner.do("GET", fmt.Sprintf("%s/%d", cr(company), id), nil, 200, "", &req)
			check()
			if req.ProductID == nil {
				bad("заявка одобрена без карточки")
				return
			}
			if c := mrx.formCard(*req.ProductID); !maps.Equal(c.Characteristics, clean) {
				bad("карточка из заявки: %v, ожидалось %v", c.Characteristics, clean)
			}
			offer := owner.newOffer(company, *req.ProductID, m{"seller_sku": "T-" + f.Code, "vat_status": "with_vat", "pack_size": "", "stock_quantity": "100",
				"city": "Алматы", "retail": lvl(500000, "piece", "1", "1"), "wholesale": nil, "large_wholesale": nil})
			owner.act(company, offer, "publish", owner.offer(company, offer).Version, 204, "")
			var n int
			must(testDB.QueryRow(`SELECT count(*) FROM public_offers WHERE id = $1`, offer).Scan(&n))
			check()
			if n != 1 {
				bad("предложение не показано в каталоге")
			}
			row.Request = "да"
			mu.Lock()
			cases = append(cases, cs)
			mu.Unlock()
		})
		if !ok && row.Ran && len(row.Errors) == 0 {
			row.Errors = append(row.Errors, "остановился на шаге «"+step+"», подробности в журнале теста")
		}
	}
	for _, c := range []*client{sa, mrx, owner} {
		c.t = t
	}
	writeTemplateReport(t, rows)
	if path := os.Getenv("TEMPLATE_CASES"); path != "" {
		b, err := json.Marshal(cases)
		must(err)
		must(os.WriteFile(path, b, 0o644))
	}
}

func without(v map[string]string, code string) map[string]string {
	out := maps.Clone(v)
	delete(out, code)
	return out
}

func controller(tp templates.Template, code string) templates.Field {
	for _, f := range tp.Attributes {
		if f.Code == code {
			return f
		}
	}
	return templates.Field{}
}

func equalCondition(a, b *templates.Condition) bool {
	if a == nil || b == nil {
		return a == b
	}
	return a.Attribute == b.Attribute && slices.Equal(a.In, b.In)
}

// card is a new card of a template category with the given characteristics.
func card(f templateFile, tp templates.Template, values map[string]string) m {
	return m{"category_id": categoryID(f.Categories[0]), "name_kk": "Тест тауар", "name_ru": "Тестовый товар", "description_kk": "Сипаттама",
		"description_ru": "Описание", "image_ids": anyPhoto, "brand_id": nil, "unit": tp.Units[0], "characteristics": asM(values),
		"gtin": m{"gtin": newGTIN(), "source_kind": "packaging", "source": "ТЕСТ"}}
}

func writeTemplateReport(t *testing.T, rows []*templateRow) {
	path := os.Getenv("TEMPLATE_REPORT")
	if path == "" {
		return
	}
	sort.Slice(rows, func(i, j int) bool { return rows[i].PDF < rows[j].PDF })
	var b strings.Builder
	passed := 0
	ran := 0
	for _, r := range rows {
		if r.Ran {
			ran++
			if len(r.Errors) == 0 {
				passed++
			}
		}
	}
	fmt.Fprintf(&b, "# Функциональная проверка шаблонов\n\nШаблонов: %d, проверено: %d, без ошибок: %d, с ошибками: %d.\n\n", len(rows), ran, passed, ran-passed)
	b.WriteString("| PDF | Категория | Код | Полей PDF | Характеристик | Обяз. | Доп. | Условных | Единиц | Загрузка | Создание | Редактирование | Сохранение | Смена категории | Фильтры | Заявка и публикация | Проверок | Результат | Ошибки |\n")
	b.WriteString("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n")
	or := func(s string) string {
		if s == "" {
			return "—"
		}
		return s
	}
	for _, r := range rows {
		result := "пройдено"
		switch {
		case !r.Ran:
			result = "не запускался"
		case len(r.Errors) > 0:
			result = "ошибка"
		}
		fmt.Fprintf(&b, "| %03d | %s | `%s` | %d | %d | %d | %d | %d | %d | %s | %s | %s | %s | %s | %s | %s | %d | %s | %s |\n", r.PDF, r.Name, r.Code, r.PDFFields,
			r.Fields, r.Required, r.Optional, r.Conditional, r.Units, or(r.Load), or(r.Create), or(r.Edit), or(r.Saved), or(r.Switch), or(r.Filters), or(r.Request),
			r.Checks, result, strings.ReplaceAll(strings.Join(r.Errors, "; "), "|", "/"))
	}
	must(os.WriteFile(path, []byte(b.String()), 0o644))
	t.Logf("report: %s (%d of %d run passed)", path, passed, ran)
}
