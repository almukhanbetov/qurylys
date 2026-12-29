// Package catalogadmin serves the catalog admin taken from KASPIGOODS (variant B,
// docs/decisions/catalog-admin.md). The screens stay as they are; this package
// answers them from the QURYLYS tables, in the shapes they expect. Stage B1 is
// read-only: every answer is built from data an MRX or a catalogue permission
// holder already sees in QURYLYS (no closed prices, no offer drafts, no seller
// codes). KASPIGOODS ideas QURYLYS does not have (translations tables, placement
// confirmation, data classes, sources) get fixed values.
package catalogadmin

import (
	"encoding/json"
	"time"
)

const (
	source          = "qurylys"
	sourceName      = "QURYLYS"
	methodManual    = "manual"
	reviewApproved  = "approved"
	statusConfirmed = "confirmed"
	classReal       = "real"
	classDemo       = "demo"
)

type Page[T any] struct {
	Items []T `json:"items"`
	Total int `json:"total"`
}

type Items[T any] struct {
	Items []T `json:"items"`
}

type Translation struct {
	Locale            string  `json:"locale"`
	Name              string  `json:"name"`
	Description       *string `json:"description,omitempty"`
	TranslationMethod string  `json:"translation_method"`
	ReviewStatus      string  `json:"review_status"`
	TranslationSource *string `json:"translation_provider"`
	TranslatedFrom    *string `json:"translated_from"`
	ReviewedBy        *string `json:"reviewed_by"`
}

func translations(kk, ru string) []Translation {
	return []Translation{
		{Locale: "kk", Name: kk, TranslationMethod: methodManual, ReviewStatus: reviewApproved},
		{Locale: "ru", Name: ru, TranslationMethod: methodManual, ReviewStatus: reviewApproved},
	}
}

type CategoryNode struct {
	ID                    int64  `json:"id"`
	ParentID              *int64 `json:"parent_id"`
	Code                  string `json:"code"`
	Slug                  string `json:"slug"`
	Level                 int    `json:"level"`
	IsLeaf                bool   `json:"is_leaf"`
	IsActive              bool   `json:"is_active"`
	PlacementStatus       string `json:"placement_status"`
	DataClass             string `json:"data_class"`
	Source                string `json:"source"`
	Name                  string `json:"name"`
	NameLocale            string `json:"name_locale"`
	NameTranslationMethod string `json:"name_translation_method"`
	NameReviewStatus      string `json:"name_review_status"`
	ChildrenCount         int    `json:"children_count"`
}

type CategoryDetail struct {
	CategoryNode
	Translations             []Translation  `json:"translations"`
	MissingLocales           []string       `json:"missing_locales"`
	Path                     []CategoryNode `json:"path"`
	ExternalMappings         []struct{}     `json:"external_mappings"`
	Synonyms                 []struct{}     `json:"synonyms"`
	Metadata                 map[string]any `json:"metadata"`
	ProductsCount            int            `json:"products_count"`
	EffectiveAttributesCount int            `json:"effective_attributes_count"`
}

type OptionInfo struct {
	ID           int64         `json:"id"`
	Code         string        `json:"code"`
	Name         string        `json:"name"`
	CategoryID   *int64        `json:"category_id"`
	SortOrder    int           `json:"sort_order"`
	IsActive     bool          `json:"is_active"`
	Source       string        `json:"source"`
	Translations []Translation `json:"translations,omitempty"`
}

type CategoryAttribute struct {
	ID                    int64          `json:"id"`
	Code                  string         `json:"code"`
	Name                  string         `json:"name"`
	NameIsCode            bool           `json:"name_is_code"`
	DataType              string         `json:"data_type"`
	Unit                  *string        `json:"unit"`
	OptionsPolicy         string         `json:"options_policy"`
	IsLocalizable         bool           `json:"is_localizable"`
	DefinedInCategoryID   int64          `json:"defined_in_category_id"`
	DefinedInCategoryCode string         `json:"defined_in_category_code"`
	InheritedDepth        int            `json:"inherited_depth"`
	IsInherited           bool           `json:"is_inherited"`
	IsRequired            bool           `json:"is_required"`
	IsFilterable          bool           `json:"is_filterable"`
	IsSearchable          bool           `json:"is_searchable"`
	IsComparable          bool           `json:"is_comparable"`
	IsVariant             bool           `json:"is_variant"`
	IsMultiple            bool           `json:"is_multiple"`
	ValidationRules       map[string]any `json:"validation_rules"`
	BindingStatus         string         `json:"binding_status"`
	AttributeStatus       string         `json:"attribute_status"`
	DataClass             string         `json:"data_class"`
	Source                string         `json:"source"`
	Options               []OptionInfo   `json:"options,omitempty"`
}

type AttributeGroupView struct {
	ID       *int64              `json:"id"`
	Code     string              `json:"code"`
	Name     string              `json:"name"`
	Required []CategoryAttribute `json:"required"`
	Optional []CategoryAttribute `json:"optional"`
}

type CategoryAttributes struct {
	CategoryID int64                `json:"category_id"`
	Locale     string               `json:"locale"`
	Total      int                  `json:"total"`
	Required   int                  `json:"required"`
	Groups     []AttributeGroupView `json:"groups"`
	Items      []CategoryAttribute  `json:"items"`
}

type AttributeRef struct {
	ID              int64   `json:"id"`
	Code            string  `json:"code"`
	Name            string  `json:"name"`
	NameIsCode      bool    `json:"name_is_code"`
	DataType        string  `json:"data_type"`
	Unit            *string `json:"unit"`
	OptionsPolicy   string  `json:"options_policy"`
	Status          string  `json:"status"`
	DataClass       string  `json:"data_class"`
	Source          string  `json:"source"`
	BoundCategories int     `json:"bound_categories"`
	OptionsCount    int     `json:"options_count"`
}

type AttributeDetail struct {
	AttributeRef
	Metadata     map[string]any `json:"metadata"`
	Translations []Translation  `json:"translations"`
	Synonyms     []struct{}     `json:"synonyms"`
	Options      []OptionInfo   `json:"options"`
	Mappings     []struct{}     `json:"mappings"`
}

type Binding struct {
	ID                    int64   `json:"id"`
	CategoryID            int64   `json:"category_id"`
	CategoryCode          string  `json:"category_code"`
	CategoryName          string  `json:"category_name"`
	CategoryPath          string  `json:"category_path"`
	Group                 *string `json:"group"`
	GroupID               *int64  `json:"group_id"`
	IsRequired            bool    `json:"is_required"`
	IsFilterable          bool    `json:"is_filterable"`
	IsVariant             bool    `json:"is_variant"`
	IsMultiple            bool    `json:"is_multiple"`
	IsExcluded            bool    `json:"is_excluded"`
	AppliesToDescendants  bool    `json:"applies_to_descendants"`
	Status                string  `json:"status"`
	Source                string  `json:"source"`
	IsDemo                bool    `json:"is_demo"`
	EffectiveInCategories int     `json:"effective_in_categories"`
	ProductsWithValues    int     `json:"products_with_values"`
}

type Unit struct {
	ID       int               `json:"id"`
	Code     string            `json:"code"`
	Quantity string            `json:"quantity"`
	IsBase   bool              `json:"is_base"`
	Symbols  map[string]string `json:"symbols"`
	Names    map[string]string `json:"names"`
	toBase   string
}

type Brand struct {
	ID           int64   `json:"id"`
	Name         string  `json:"name"`
	Slug         string  `json:"slug"`
	DisplayName  *string `json:"display_name"`
	Manufacturer *string `json:"manufacturer"`
	CountryCode  *string `json:"country_code"`
	Website      *string `json:"website"`
	IsActive     bool    `json:"is_active"`
	Source       string  `json:"source"`
	IsDemo       bool    `json:"is_demo"`
	Products     int     `json:"products"`
	Categories   int     `json:"categories"`
}

type Country struct {
	Code string `json:"code"`
	Name string `json:"name"`
}

type Overview struct {
	Categories        int            `json:"categories"`
	RootCategories    int            `json:"root_categories"`
	Subcategories     int            `json:"subcategories"`
	LeafCategories    int            `json:"leaf_categories"`
	Attributes        int            `json:"attributes"`
	AttributeGroups   int            `json:"attribute_groups"`
	AttributeOptions  int            `json:"attribute_options"`
	Products          int            `json:"products"`
	ProductsByStatus  map[string]int `json:"products_by_status"`
	Variants          int            `json:"variants"`
	Brands            int            `json:"brands"`
	Manufacturers     int            `json:"manufacturers"`
	Sellers           int            `json:"sellers"`
	Offers            int            `json:"offers"`
	Sources           int            `json:"sources"`
	Units             int            `json:"units"`
	CategoriesByClass map[string]int `json:"categories_by_class"`
	Confirmation      []struct{}     `json:"confirmation"`
	RecentImports     []struct{}     `json:"recent_imports"`
}

type ProductListItem struct {
	ID                  int64        `json:"id"`
	SKU                 *string      `json:"sku"`
	Slug                string       `json:"slug"`
	Name                *string      `json:"name"`
	Brand               *string      `json:"brand"`
	Model               *string      `json:"model"`
	PrimaryCategoryID   int64        `json:"primary_category_id"`
	PrimaryCategoryCode string       `json:"primary_category_code"`
	PrimaryCategoryName string       `json:"primary_category_name"`
	Status              string       `json:"status"`
	Variants            int          `json:"variants"`
	AttributeValues     int          `json:"attribute_values"`
	MinPrice            *json.Number `json:"min_price"` // tenge, exact decimal from tiyn (never float)
	Offers              int          `json:"offers"`
	Source              string       `json:"source"`
	IsDemo              bool         `json:"is_demo"`
	UpdatedAt           time.Time    `json:"updated_at"`
}

type CategoryRef struct {
	ID        int64  `json:"id"`
	Code      string `json:"code"`
	Name      string `json:"name"`
	Path      string `json:"path"`
	IsLeaf    bool   `json:"is_leaf"`
	IsActive  bool   `json:"is_active"`
	IsPrimary bool   `json:"is_primary"`
	DataClass string `json:"data_class"`
	Source    string `json:"source"`
}

type ProductTranslation struct {
	Locale              string  `json:"locale"`
	Name                string  `json:"name"`
	ShortDescription    *string `json:"short_description"`
	Description         *string `json:"description"`
	TranslationMethod   string  `json:"translation_method"`
	TranslationProvider *string `json:"translation_provider"`
	ReviewStatus        string  `json:"review_status"`
}

type AttrValue struct {
	ID              int64        `json:"id"`
	AttributeID     int64        `json:"attribute_id"`
	AttributeCode   string       `json:"attribute_code"`
	AttributeName   string       `json:"attribute_name"`
	DataType        string       `json:"data_type"`
	Locale          *string      `json:"locale"`
	OptionID        *int64       `json:"option_id"`
	OptionCode      *string      `json:"option_code"`
	ValueString     *string      `json:"value_string"`
	ValueInteger    *json.Number `json:"value_integer"`
	ValueDecimal    *string      `json:"value_decimal"`
	ValueBoolean    *bool        `json:"value_boolean"`
	ValueDate       *string      `json:"value_date"`
	ValueRange      *string      `json:"value_range"`
	Unit            *string      `json:"unit"`
	ValueNormalized *string      `json:"value_normalized"`
	AttributeUnit   *string      `json:"attribute_unit"`
	Display         string       `json:"display"`
	Position        int          `json:"position"`
	Source          *string      `json:"source"`
	InCategory      bool         `json:"in_category"`
	GroupName       *string      `json:"group_name"`
	isVariant       bool         // the template marks it as an axis of variants
}

type Variant struct {
	ID         int64       `json:"id"`
	SKU        *string     `json:"sku"`
	VariantKey *string     `json:"variant_key"`
	IsDefault  bool        `json:"is_default"`
	Status     string      `json:"status"`
	SortOrder  int         `json:"sort_order"`
	Values     []AttrValue `json:"values"`
	Barcodes   []string    `json:"barcodes"`
}

type Media struct {
	ID              int64             `json:"id"`
	VariantID       *int64            `json:"variant_id"`
	MediaType       string            `json:"media_type"`
	SourceURL       *string           `json:"source_url"`
	StorageKey      *string           `json:"storage_key"`
	MimeType        *string           `json:"mime_type"`
	Width           *int              `json:"width"`
	Height          *int              `json:"height"`
	Alt             map[string]string `json:"alt"`
	IsPrimary       bool              `json:"is_primary"`
	SortOrder       int               `json:"sort_order"`
	LicenseType     string            `json:"license_type"`
	RightsHolder    *string           `json:"rights_holder"`
	RightsConfirmed bool              `json:"rights_confirmed"`
	Source          *string           `json:"source"`
}

type Identifier struct {
	ID              int64   `json:"id"`
	Kind            string  `json:"kind"`
	Type            string  `json:"type"`
	Scope           string  `json:"scope"`
	Value           string  `json:"value"`
	GTIN14          *string `json:"gtin14,omitempty"`
	CheckDigitValid *bool   `json:"check_digit_valid,omitempty"`
	IsPrimary       bool    `json:"is_primary"`
	VariantID       *int64  `json:"variant_id"`
	VariantSKU      *string `json:"variant_sku"`
	Source          *string `json:"source"`
}

type Price struct {
	City      *string     `json:"city"`
	PriceType string      `json:"price_type"`
	Amount    json.Number `json:"amount"` // tenge, exact decimal from tiyn
	Currency  string      `json:"currency"`
	ValidFrom time.Time   `json:"valid_from"`
	ValidTo   *time.Time  `json:"valid_to"`
	IsCurrent bool        `json:"is_current"`
}

// Offer is a public offer of the card (offers.ListByProduct): what any visitor
// sees, nothing more. Seller codes, drafts and wholesale stay closed (N1, S3).
type Offer struct {
	SellerID       int64       `json:"seller_id"`
	SellerCode     string      `json:"seller_code"`
	Seller         string      `json:"seller"`
	SellerSKU      string      `json:"seller_sku"`
	SellerTitle    *string     `json:"seller_title"`
	MatchStatus    string      `json:"match_status"`
	MatchMethod    *string     `json:"match_method"`
	VariantSKU     *string     `json:"variant_sku"`
	OfferID        *int64      `json:"offer_id"`
	Condition      *string     `json:"condition"`
	Status         *string     `json:"status"`
	WarrantyMonths *int        `json:"warranty_months"`
	StockAvailable json.Number `json:"stock_available"`
	Prices         []Price     `json:"prices"`
	Source         string      `json:"source"`
	SourceIsDemo   bool        `json:"source_is_demo"`
}

type Violation struct {
	ErrorCode   string `json:"error_code"`
	AttributeID *int64 `json:"attribute_id"`
	VariantID   *int64 `json:"variant_id"`
	Message     string `json:"message"`
}

type ProductCard struct {
	ID                     int64                `json:"id"`
	SKU                    *string              `json:"sku"`
	Slug                   string               `json:"slug"`
	BrandID                *int64               `json:"brand_id"`
	Brand                  *string              `json:"brand"`
	ManufacturerID         *int64               `json:"manufacturer_id"`
	Manufacturer           *string              `json:"manufacturer"`
	Model                  *string              `json:"model"`
	ManufacturerPartNumber *string              `json:"manufacturer_part_number"`
	CountryOfOrigin        *string              `json:"country_of_origin"`
	Status                 string               `json:"status"`
	Version                int                  `json:"version"`
	Source                 string               `json:"source"`
	SourceName             string               `json:"source_name"`
	IsDemo                 bool                 `json:"is_demo"`
	ExtraAttributes        map[string]any       `json:"extra_attributes"`
	PublishedAt            *time.Time           `json:"published_at"`
	CreatedAt              time.Time            `json:"created_at"`
	UpdatedAt              time.Time            `json:"updated_at"`
	Name                   *string              `json:"name"`
	PrimaryCategory        CategoryRef          `json:"primary_category"`
	Categories             []CategoryRef        `json:"categories"`
	Translations           []ProductTranslation `json:"translations"`
	Values                 []AttrValue          `json:"values"`
	Variants               []Variant            `json:"variants"`
	Media                  []Media              `json:"media"`
	Identifiers            []Identifier         `json:"identifiers"`
	Offers                 []Offer              `json:"offers"`
	Sources                []SourceUse          `json:"sources"`
	Validation             []Violation          `json:"validation"`
}

// SourceUse is where a part of the card came from, as far as QURYLYS knows it:
// the request of a company, a moderator, the demo seed, the confirmation of
// the GTIN and the uploaded photos. Nothing is shown that was not recorded.
type SourceUse struct {
	Source string `json:"source"`
	Name   string `json:"name"`
	Kind   string `json:"kind"`
	IsDemo bool   `json:"is_demo"`
	Entity string `json:"entity"`
	Count  int    `json:"count"`
}

// Manufacturer is a name typed in cards; QURYLYS has no list of manufacturers.
type Manufacturer struct {
	Name     string `json:"name"`
	Products int    `json:"products"`
}

type GTINCard struct {
	ID     int64   `json:"id"`
	Name   string  `json:"name"`
	SKU    *string `json:"sku"`
	IsDemo bool    `json:"is_demo"`
}
