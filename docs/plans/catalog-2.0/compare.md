# Шаблоны: формат 1 → формат 2

Файл создаёт `make catalog-v2-compare`. Сравнение поле в поле: порядок, обязательность, фильтр, поиск, вариант, условие показа, источник PDF, названия kk/ru, значения списков (код, kk, ru, порядок), пределы, единицы продажи, упаковка, GTIN.

Шаблонов: 310. Без изменений: 109. Замен кода (объединение): 185. Списков с несколькими значениями: 86. Нормализация единицы: 1. Разделение поля: 1. С базовым набором: 12. Решений этапа 8 (по использованиям): 49. Неутверждённых различий: 0.

| Шаблон | Название | Изменения |
|---|---|---|
| 001 drill-bits | Свёрла и буры | drill_purpose: список → несколько значений |
| 002 bits-and-holders | Биты и держатели | dlina_mm → length_mm |
| 003 core-bits | Коронки и алмазные коронки | core_bits_naznachenie: список → несколько значений |
| 004 cutting-discs | Пильные и отрезные диски | cutting_discs_naznachenie: список → несколько значений; tolschina_mm → thickness_mm |
| 005 sanding-discs-belts | Шлифовальные диски и ленты | этап 8: razmer: ru «Размер» → «Размер, мм»; sanding_discs_belts_naznachenie: список → несколько значений; sanding_discs_belts_material_abraziva → abrasive_material |
| 006 router-bits | Фрезы | router_bits_material_obrabotki: список → несколько значений; rabochaya_dlina_mm → working_length_mm |
| 007 jigsaw-blades | Полотна для лобзиков | rabochaya_dlina_mm → working_length_mm |
| 008 mixing-paddles | Насадки и венчики для миксеров | dlina_mm → length_mm; mixing_paddles_material → steel_aluminium_material |
| 009 welding-consumables | Сварочные расходники | welding_consumables_tip_zaschitnoy_sredy: список → несколько значений |
| 010 tape-measures | Рулетки | без изменений |
| 011 laser-levels | Лазерные уровни | без изменений |
| 012 surveying-tools | Нивелиры и теодолиты | без изменений |
| 013 distance-meters | Дальномеры | без изменений |
| 014 calipers-micrometers | Штангенциркули и микрометры | без изменений |
| 015 levels-squares | Уровни и угольники | без изменений |
| 016 testers-detectors | Тестеры и детекторы | без изменений |
| 017 manual-screwdrivers | Отвёртки | без изменений |
| 018 wrenches-ratchets | Ключи и трещотки | wrenches_ratchets_material → tool_steel_material; dlina_mm → length_mm |
| 019 pliers | Пассатижи и клещи | dlina_mm → length_mm; pliers_naznachenie: список → несколько значений; pliers_pokrytie → metal_coating |
| 020 hammers-mallets | Молотки и резиновые киянки | dlina_mm → length_mm |
| 021 chisels | Зубила и стамески | dlina_mm → length_mm; chisels_naznachenie: список → несколько значений; chisels_material → tool_steel_material; chisels_tip_rukoyatki → handle_type |
| 022 hand-saws | Ручные пилы | hand_saws_naznachenie: список → несколько значений |
| 023 plastering-painting-tools | Штукатурно-малярные инструменты | plastering_painting_tools_tip_rukoyatki → handle_type; plastering_painting_tools_naznachenie: список → несколько значений |
| 024 tiling-tools | Инструменты для плитки | tiling_tools_naznachenie: список → несколько значений |
| 025 woodworking-tools | Столярные инструменты | woodworking_tools_naznachenie: список → несколько значений; woodworking_tools_regulirovka → has_adjustment |
| 026 plumbing-tools | Сантехнические инструменты | plumbing_tools_naznachenie: список → несколько значений; plumbing_tools_material → tool_steel_material |
| 027 threading-tools | Резьбонарезные инструменты | threading_tools_material → tool_steel_material |
| 028 tool-sets | Наборы инструментов | tool_sets_naznachenie: список → несколько значений; tool_sets_material → tool_steel_material |
| 029 welding-machines | Сварочные аппараты | без изменений |
| 030 plasma-cutters | Аппараты плазменной резки | без изменений |
| 031 welding-protection | Сварочные маски и защита | без изменений |
| 032 welding-torches-cables | Сварочные горелки и кабели | без изменений |
| 033 air-impact-wrenches | Пневмогайковёрты | без изменений |
| 034 air-grinders | Пневмошлифмашины | этап 8: air_grinders_tip_mashiny.orbitalnaya: kk «орбитальная» → «орбиталық»; этап 8: razmer_podoshvy_ili_diska: ru «Размер подошвы или диска» → «Размер подошвы или диска, мм» |
| 035 staplers-nailers | Степлеры и нейлеры | staplers_nailers_regulirovka → has_adjustment |
| 036 compressors-air-fittings | Компрессоры и пневмофитинги | без изменений |
| 037 rotary-hammers | Перфораторы | без изменений |
| 038 demolition-hammers | Отбойные молотки | без изменений |
| 039 angle-grinders | Угловые шлифмашины | angle_grinders_regulirovka_oborotov → rpm_control |
| 040 polishing-machines | Полировальные машины | базовый набор power-tools-power; polishing_machines_regulirovka_oborotov → rpm_control |
| 041 belt-sanders | Ленточные шлифмашины | базовый набор power-tools-power; belt_sanders_regulirovka_skorosti → speed_control |
| 042 orbital-sanders | Эксцентриковые шлифмашины | базовый набор power-tools-power |
| 043 sheet-sanders | Плоскошлифовальные машины | базовый набор power-tools-power |
| 044 jigsaws | Электролобзики | базовый набор power-tools-power |
| 045 circular-saws | Дисковые пилы | базовый набор power-tools-power |
| 046 miter-saws | Торцовочные пилы | без изменений |
| 047 reciprocating-saws | Сабельные пилы | базовый набор power-tools-power |
| 048 chainsaws | Бензопилы и электропилы | chainsaws_tip_pitaniya → drive_power_type |
| 049 routers | Фрезеры | базовый набор power-tools-power; routers_regulirovka_skorosti → speed_control |
| 050 electric-planers | Электрорубанки | базовый набор power-tools-power |
| 051 construction-mixers | Строительные миксеры | базовый набор power-tools-power |
| 052 heat-guns | Строительные фены | moschnost_vt → power_w |
| 053 wall-chasers | Штроборезы | без изменений |
| 054 cut-off-machines | Отрезные машины | cut_off_machines_naznachenie: список → несколько значений |
| 055 earth-augers | Мотобуры и электробуры | earth_augers_tip_pitaniya → drive_power_type |
| 056 multi-tools | Реноваторы | базовый набор power-tools-power |
| 057 electric-shears | Электроножницы | без изменений |
| 058 rebar-tools | Инструменты для резки и вязки арматуры | rebar_tools_naznachenie: список → несколько значений |
| 059 batteries-chargers | Аккумуляторы и зарядные устройства | без изменений |
| 060 screwdrivers | Шуруповёрты | без изменений |
| 061 drills | Дрели | базовый набор power-tools-power |
| 062 mounting-foams | Монтажные пены | foam_purpose: список → несколько значений |
| 063 sealants | Герметики | sealants_naznachenie: список → несколько значений |
| 064 adhesives-liquid-nails | Клеи и жидкие гвозди | adhesives_liquid_nails_naznachenie: список → несколько значений |
| 065 foam-cleaners | Очистители монтажной пены | obem_ml → volume_ml |
| 066 foam-sealant-guns | Пистолеты для пены и герметика | без изменений |
| 067 construction-tapes | Строительные ленты и скотчи | shirina_mm → width_mm; construction_tapes_naznachenie: список → несколько значений |
| 068 reinforcement-meshes | Малярные сетки и серпянки | shirina_mm → width_mm |
| 069 damper-tapes | Демпферные ленты | shirina_mm → width_mm; tolschina_mm → thickness_mm; damper_tapes_naznachenie: список → несколько значений |
| 070 abrasive-meshes | Абразивные сетки | abrasive_meshes_naznachenie: список → несколько значений; abrasive_meshes_material_abraziva → abrasive_material |
| 071 primers | Грунтовки | primers_naznachenie → interior_exterior_use; primers_osnovanie → substrate; substrate: список → несколько значений |
| 072 plasters | Штукатурки | plasters_osnova → plaster_binder; plasters_naznachenie → interior_exterior_use; plasters_sposob_naneseniya → application_method |
| 073 putties | Шпатлёвки | без изменений |
| 074 floor-leveling-mixes | Ровнители и наливные полы | floor_leveling_mixes_osnovanie → substrate; substrate: список → несколько значений; floor_leveling_mixes_sposob_naneseniya → application_method |
| 075 masonry-mixes | Кладочные смеси и клеи | masonry_mixes_naznachenie: список → несколько значений |
| 076 tile-adhesives-grouts | Плиточные клеи и затирки | tile_adhesives_grouts_osnova → adhesive_base; tile_adhesives_grouts_naznachenie: список → несколько значений |
| 077 mortar-additives | Добавки для растворов | mortar_additives_naznachenie: список → несколько значений |
| 078 concrete-repair-mixes | Ремонтные смеси для бетона | concrete_repair_mixes_naznachenie: список → несколько значений; concrete_repair_mixes_sposob_naneseniya → application_method |
| 079 bulk-materials | Сыпучие материалы | bulk_materials_forma_postavki → bulk_delivery_form; этап 8: vlazhnost: kk «Ылғалдылығы (мәтін)» → «Ылғалдылығы» |
| 080 thermal-insulation | Теплоизоляция | tolschina_mm → thickness_mm |
| 081 waterproofing | Гидроизоляция | waterproofing_naznachenie: список → несколько значений; tolschina_mm → thickness_mm; waterproofing_osnovanie → substrate; substrate: список → несколько значений; waterproofing_sposob_naneseniya: список → несколько значений |
| 082 vapor-barriers | Пароизоляция | без изменений |
| 083 sound-insulation | Звукоизоляция | tolschina_mm → thickness_mm; sound_insulation_naznachenie: список → несколько значений |
| 084 construction-tarps | Строительные тенты | construction_tarps_vlagostoykost → moisture_resistance |
| 085 fire-resistant-materials | Огнестойкие материалы | fire_resistant_materials_naznachenie: список → несколько значений; tolschina_mm → thickness_mm |
| 086 drywall-profiles | Профили для гипсокартона | drywall_profiles_material → profile_material; drywall_profiles_pokrytie → metal_coating |
| 087 drywall-fasteners | Подвесы и крепления для гипсокартона | drywall_fasteners_naznachenie: список → несколько значений; tolschina_mm → thickness_mm; drywall_fasteners_material → steel_aluminium_material |
| 088 drywall | Гипсокартон | drywall_vlagostoykost → moisture_resistance |
| 089 lumber | Пиломатериалы | lumber_poroda → wood_species; этап 8: vlazhnost: kk «Ылғалдылығы (мәтін)» → «Ылғалдылығы» |
| 090 wood-panels | Древесные плитные материалы | tolschina_mm → thickness_mm; wood_panels_vlagostoykost → moisture_resistance |
| 091 wood-finishing-materials | Деревянные отделочные материалы | wood_finishing_materials_poroda → wood_species; этап 8: vlazhnost: kk «Ылғалдылығы (мәтін)» → «Ылғалдылығы» |
| 092 decking-boards | Террасные доски | без изменений |
| 093 sip-panels | СИП-панели | tolschina_mm → thickness_mm; этап 8: tolschina_sloev: kk «Қабаттар қалыңдығы, мм» → «Қабаттар қалыңдығы» |
| 094 construction-sand | Строительный песок | sand_purpose: список → несколько значений |
| 095 crushed-stone-gravel | Щебень, гравий и отсев | без изменений |
| 096 cement | Цемент | без изменений |
| 097 ready-mix-concrete | Товарный бетон | ready_mix_concrete_naznachenie: список → несколько значений |
| 098 reinforced-concrete-products | Железобетонные изделия | без изменений |
| 099 acrylic-glass | Оргстекло и акрил | tolschina_mm → thickness_mm |
| 100 engineering-polymers | Капролон, фторопласт и полиуретан | этап 8: razmery → razmery_mm; engineering_polymers_naznachenie: список → несколько значений |
| 101 bricks | Кирпич | этап 8: brick_purpose.paving: kk «жол төсейтін» → «тротуарлық» |
| 102 aerated-blocks | Газоблоки | без изменений |
| 103 wall-materials | Стеновые материалы | wall_materials_naznachenie: список → несколько значений |
| 104 blocks | Блоки | blocks_naznachenie: список → несколько значений |
| 105 tile-leveling-clips | Зажимы СВП | tile_leveling_clips_tip_sistemy → leveling_system_type; tile_leveling_clips_material → plastic_part_material |
| 106 tile-leveling-wedges | Клинья СВП | tile_leveling_wedges_tip_sistemy → leveling_system_type; tile_leveling_wedges_material → plastic_part_material |
| 107 tile-leveling-system-sets | Комплекты СВП | tile_leveling_system_sets_tip_sistemy → leveling_system_type; этап 8: tolschina_plitki: kk «Тақта қалыңдығы, мм» → «Тақта қалыңдығы» |
| 108 plastering-beacons | Штукатурные маяки | tolschina_mm → thickness_mm; plastering_beacons_pokrytie → metal_coating; plastering_beacons_naznachenie → interior_exterior_use |
| 109 plastering-corner-profiles | Угловые штукатурные профили | plastering_corner_profiles_material → profile_material; plastering_corner_profiles_pokrytie → metal_coating; ugol_gradusy: единица градусы → ° |
| 110 tile-guide-profiles | Направляющие профили для плитки | этап 8: razmer_secheniya: ru «Размер сечения» → «Размер сечения, мм»; tile_guide_profiles_pokrytie → metal_coating |
| 111 expansion-joint-profiles | Деформационные профили | без изменений |
| 112 wall-plastering-beacons | Маяки для стен | wall_plastering_beacons_material → profile_material; tolschina_mm → thickness_mm; wall_plastering_beacons_pokrytie → metal_coating |
| 113 floor-screed-beacons | Маяки для пола | floor_screed_beacons_material → profile_material; floor_screed_beacons_regulirovka → has_adjustment; floor_screed_beacons_pokrytie → metal_coating |
| 114 galvanized-beacons | Оцинкованные маяки | galvanized_beacons_naznachenie → wall_floor_use; shirina_mm → width_mm |
| 115 plastic-beacons | Пластиковые маяки | tolschina_mm → thickness_mm; plastic_beacons_naznachenie → wall_floor_use; shirina_mm → width_mm |
| 116 reinforced-corner-meshes | Армирующие угловые сетки | без изменений |
| 117 svp-system | СВП - система выравнивания плитки | svp_system_tip_sistemy → leveling_system_type |
| 118 steel-pipes | Стальные трубы | без изменений |
| 119 metal-sheets | Металлические листы | tolschina_mm → thickness_mm |
| 120 steel-beams-angles | Швеллеры, двутавры и уголки | без изменений |
| 121 construction-meshes | Строительные сетки | construction_meshes_pokrytie → metal_coating |
| 122 non-ferrous-metals | Цветной металлопрокат | этап 8: razmery → razmery_mm |
| 123 screw-piles | Винтовые сваи | без изменений |
| 124 rebar | Арматура | без изменений |
| 125 profile-pipe | Профильная труба | без изменений |
| 126 kitchen-faucets | Кухонные смесители | kitchen_faucets_material_korpusa → faucet_body_material; kitchen_faucets_tip_upravleniya → faucet_control; kitchen_faucets_podklyuchenie → faucet_connection |
| 127 basin-faucets | Смесители для раковин | basin_faucets_material → sanitary_fitting_material; basin_faucets_tip_upravleniya → faucet_control; basin_faucets_podklyuchenie → faucet_connection |
| 128 bath-shower-faucets | Смесители для ванны и душа | bath_shower_faucets_material_korpusa → faucet_body_material |
| 129 faucet-parts | Комплектующие для смесителей | faucet_parts_material → sanitary_fitting_material |
| 130 shower-sets | Души и душевые гарнитуры | без изменений |
| 131 shower-hoses | Душевые шланги | без изменений |
| 132 shower-holders-rails | Держатели и стойки для душа | без изменений |
| 133 shower-trays-enclosures | Душевые поддоны и ограждения | этап 8: vysota_mm → enclosure_height_mm |
| 134 toilets | Унитазы | без изменений |
| 135 toilet-bidet-seats | Сиденья для унитазов и биде | без изменений |
| 136 toilet-installation-systems | Инсталляции | toilet_installation_systems_naznachenie: список → несколько значений |
| 137 toilet-cisterns-parts | Сливные бачки и комплектующие | без изменений |
| 138 bathtubs | Ванны | без изменений |
| 139 bathtub-frames-legs | Каркасы и ножки для ванн | bathtub_frames_legs_material → frame_material |
| 140 bathtub-screens-curtains | Экраны и шторки для ванн | без изменений |
| 141 washbasins-pedestals | Раковины и пьедесталы | без изменений |
| 142 kitchen-sinks | Кухонные мойки | этап 8: razmer_vyreza: kk «Ойық өлшемі, мм» → «Ойық өлшемі» |
| 143 siphons | Сифоны | siphons_naznachenie: список → несколько значений; этап 8: diametr_vkhoda_i_vykhoda: ru «Диаметр входа и выхода» → «Диаметр входа и выхода, мм» |
| 144 floor-drains | Трапы и сливные системы | без изменений |
| 145 ppr-pipes-fittings | Полипропиленовые трубы и фитинги | без изменений |
| 146 metal-plastic-pipes-fittings | Металлопластиковые трубы и фитинги | без изменений |
| 147 hdpe-pipes-fittings | ПНД трубы и фитинги | hdpe_pipes_fittings_naznachenie: список → несколько значений |
| 148 steel-pipes-fittings | Стальные трубы и фитинги | без изменений |
| 149 sewer-pipes-fittings | Канализационные трубы и фитинги | без изменений |
| 150 flanges-connectors | Фланцы и соединители | без изменений |
| 151 water-pumps | Водяные насосы | без изменений |
| 152 water-filters | Фильтры для воды | water_filters_naznachenie: список → несколько значений |
| 153 filter-cartridges-parts | Картриджи и комплектующие для фильтров | без изменений |
| 154 water-tanks-accumulators | Баки и гидроаккумуляторы | без изменений |
| 155 taps-shutoff-valves | Краны и запорные клапаны | taps_shutoff_valves_material → sanitary_fitting_material |
| 156 water-manifolds | Коллекторы и коллекторные группы | water_manifolds_naznachenie: список → несколько значений |
| 157 water-flow-meters | Счётчики воды и расходомеры | без изменений |
| 158 water-leak-protection | Системы защиты от протечек | без изменений |
| 159 access-panels-pipe-clamps | Ревизионные люки и сантехнические хомуты | access_panels_pipe_clamps_regulirovka → has_adjustment |
| 160 wallpapers | Обои | без изменений |
| 161 wall-panels | Стеновые панели | wall_panels_naznachenie: список → несколько значений |
| 162 decorative-plasters | Декоративные штукатурки | decorative_plasters_osnova → paint_base; decorative_plasters_sposob_naneseniya → application_method |
| 163 wall-paints | Краски для стен | wall_paints_osnova → paint_base; wall_paints_naznachenie: список → несколько значений; wall_paints_stepen_bleska → gloss_level |
| 164 kitchen-backsplashes-wall-boards | Кухонные фартуки и стеновые плиты | tolschina_mm → thickness_mm |
| 165 laminate | Ламинат | tolschina_mm → thickness_mm; laminate_vlagostoykost → moisture_resistance |
| 166 parquet-engineered-boards | Паркет и инженерная доска | без изменений |
| 167 linoleum | Линолеум | без изменений |
| 168 carpet-flooring | Ковровые покрытия | без изменений |
| 169 floor-underlays-skirting | Подложки и напольные плинтусы | этап 8: tolschina_podlozhki_ili_sechenie_plintusa: ru «Толщина подложки или сечение плинтуса» → «Толщина подложки или сечение плинтуса, мм»; этап 8: razmery: kk «Өлшемдері, мм» → «Өлшемдері» |
| 170 ceramic-tiles | Керамическая плитка | tile_purpose: список → несколько значений |
| 171 tile-accessories | Комплектующие для плитки | этап 8: razmery → razmery_mm; tile_accessories_pokrytie → metal_coating |
| 172 stretch-ceilings-accessories | Натяжные потолки и комплектующие | без изменений |
| 173 slatted-ceilings | Реечные потолки | slatted_ceilings_pokrytie → metal_coating |
| 174 ceiling-moldings | Потолочные плинтусы | без изменений |
| 175 entrance-doors | Входные двери | entrance_doors_storona_otkryvaniya → opening_side |
| 176 interior-doors | Межкомнатные двери | interior_doors_storona_otkryvaniya → opening_side |
| 177 door-frames-trims-extensions | Дверные коробки, наличники и доборы | без изменений |
| 178 door-handles-locks-hinges | Дверные ручки, замки и петли | door_handles_locks_hinges_naznachenie: список → несколько значений; этап 8: ustanovochnye_razmery: ru «Установочные размеры» → «Установочные размеры, мм»; door_handles_locks_hinges_storona_otkryvaniya → opening_side |
| 179 doorbells-closers | Дверные звонки и доводчики | doorbells_closers_naznachenie: список → несколько значений |
| 180 pvc-windows | Пластиковые окна | без изменений |
| 181 roof-windows | Мансардные окна | без изменений |
| 182 window-sills-drips-reveals | Подоконники, отливы и откосы | tolschina_mm → thickness_mm |
| 183 window-hardware-seals | Оконная фурнитура и уплотнители | этап 8: razmery: kk «Өлшемдері, мм» → «Өлшемдері»; window_hardware_seals_storona_otkryvaniya → opening_side |
| 184 mosquito-screens | Москитные сетки | без изменений |
| 185 construction-ladders-stepladders | Строительные лестницы и стремянки | этап 8: construction_ladders_stepladders_material.stekloplastik: kk «стеклопластик» → «шыныпластик»; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 186 stair-components | Элементы лестниц | без изменений |
| 187 interfloor-stairs | Межэтажные лестницы | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 188 sockets-switches | Розетки и выключатели | sockets_switches_tip_montazha → installation_type |
| 189 extension-cords-splitters | Удлинители и разветвители | без изменений |
| 190 socket-boxes | Подрозетники и монтажные коробки | socket_boxes_tip_montazha → installation_type |
| 191 cables-wires | Кабели и провода | без изменений |
| 192 cable-trays-conduits | Кабель-каналы и трубы | без изменений |
| 193 terminals-connectors | Клеммы, наконечники и соединители | без изменений |
| 194 circuit-breakers-rcd | Автоматические выключатели и УЗО | без изменений |
| 195 electrical-panels-accessories | Электрощиты и комплектующие | без изменений |
| 196 electricity-meters | Электросчётчики | без изменений |
| 197 power-supplies-transformers | Блоки питания и трансформаторы | moschnost_vt_va → active_power_w, apparent_power_va |
| 198 power-stations-generators | Электростанции и генераторы | без изменений |
| 199 contactors-relays | Контакторы и реле | без изменений |
| 200 heat-blowers | Тепловые пушки | без изменений |
| 201 gas-heaters-cylinders | Газовые обогреватели и баллоны | без изменений |
| 202 fireplaces-stoves | Камины и печи | fireplaces_stoves_vid_topliva → fuel_type; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 203 heat-transfer-fluids | Теплоносители и химические средства | heat_transfer_fluids_naznachenie: список → несколько значений |
| 204 heating-radiators | Радиаторы отопления | без изменений |
| 205 convectors | Конвекторы | moschnost_vt → power_w |
| 206 radiator-accessories | Комплектующие для радиаторов | без изменений |
| 207 towel-warmers | Полотенцесушители | без изменений |
| 208 gas-boilers | Газовые котлы | gas_boilers_sposob_montazha → boiler_mounting; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері»; gas_boilers_upravlenie → boiler_control |
| 209 electric-boilers | Электрические котлы | electric_boilers_sposob_montazha → boiler_mounting; electric_boilers_upravlenie → boiler_control; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 210 solid-fuel-boilers | Твердотопливные котлы | без изменений |
| 211 boiler-accessories | Комплектующие для котлов | этап 8: razmery: kk «Өлшемдері, мм» → «Өлшемдері» |
| 212 electric-underfloor-heating | Электрический тёплый пол | этап 8: moschnost: ru «Мощность» → «Мощность, Вт или Вт/м²»; tolschina_mm → thickness_mm; electric_underfloor_heating_tip_pokrytiya: список → несколько значений |
| 213 water-underfloor-heating | Водяной тёплый пол | без изменений |
| 214 thermostats-sensors | Терморегуляторы и датчики | без изменений |
| 215 underfloor-heating-accessories | Комплектующие для тёплого пола | underfloor_heating_accessories_naznachenie: список → несколько значений |
| 216 ventilators | Вентиляторы | moschnost_vt → power_w; этап 8: shum_db_db: ru «Шум, дБ» → «Уровень шума» |
| 217 duct-fans | Канальные вентиляторы | этап 8: razmer_podklyucheniya_2: ru «Размер подключения» → «Размер подключения, мм»; moschnost_vt → power_w |
| 218 industrial-fans | Промышленные вентиляторы | industrial_fans_pitanie → mains_voltage; этап 8: razmery: kk «Өлшемдері, мм» → «Өлшемдері» |
| 219 air-ducts | Воздуховоды | без изменений |
| 220 flexible-air-ducts | Гибкие воздуховоды | без изменений |
| 221 ventilation-grilles-diffusers | Вентиляционные решётки и диффузоры | этап 8: ustanovochnye_razmery: ru «Установочные размеры» → «Установочные размеры, мм» |
| 222 air-filters | Воздушные фильтры | без изменений |
| 223 heat-recovery-units | Рекуператоры | moschnost_vt → power_w |
| 224 air-curtains | Воздушные завесы | dlina_mm → length_mm; air_curtains_pitanie → mains_voltage |
| 225 smoke-extraction-systems | Системы дымоудаления | без изменений |
| 226 ventilation-accessories | Комплектующие для вентиляции | ventilation_accessories_pokrytie → metal_coating |
| 227 ventilation-units | Вентиляционные установки | ventilation_units_pitanie → mains_voltage; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 228 plaster | Штукатурные смеси | plaster_osnova → plaster_binder; plaster_naznachenie → interior_exterior_use; plaster_sposob_naneseniya → application_method |
| 229 tile-adhesive | Плиточный клей | tile_adhesive_osnova → adhesive_base; tile_adhesive_naznachenie → interior_exterior_use; tile_adhesive_osnovanie → substrate; substrate: список → несколько значений |
| 230 interior-paints | Краски для внутренних работ | interior_paints_osnova → paint_base; interior_paints_osnovanie → substrate; substrate: список → несколько значений; interior_paints_stepen_bleska → gloss_level |
| 231 exterior-paints | Краски для наружных работ | exterior_paints_osnova → paint_base; exterior_paints_osnovanie → substrate; substrate: список → несколько значений; exterior_paints_stepen_bleska → gloss_level |
| 232 universal-paints | Универсальные краски | universal_paints_osnova → paint_base; universal_paints_stepen_bleska → gloss_level; universal_paints_mesto_primeneniya → work_location |
| 233 enamels | Эмали | enamels_naznachenie: список → несколько значений; enamels_stepen_bleska → gloss_level |
| 234 varnishes | Лаки | varnishes_osnovanie: список → несколько значений; varnishes_stepen_bleska → gloss_level |
| 235 wood-paints-impregnations | Краски и пропитки для дерева | wood_paints_impregnations_naznachenie: список → несколько значений; wood_paints_impregnations_mesto_primeneniya → work_location |
| 236 metal-paints | Краски по металлу | metal_paints_tip_metalla → metal_type |
| 237 concrete-paints | Краски по бетону | concrete_paints_osnova → paint_base; concrete_paints_naznachenie: список → несколько значений; concrete_paints_stepen_bleska → gloss_level |
| 238 anti-corrosion-coatings | Антикоррозионные покрытия | без изменений |
| 239 primer-enamels | Грунт-эмали | primer_enamels_tip_metalla → metal_type |
| 240 solvents-thinners | Растворители и разбавители | solvents_thinners_naznachenie: список → несколько значений |
| 241 paint-removers | Смывки для краски | без изменений |
| 242 paint-pigments-colorants | Пигменты и колеры для краски | без изменений |
| 243 fire-retardant-paints | Огнезащитные краски | fire_retardant_paints_osnovanie: список → несколько значений; fire_retardant_paints_naznachenie → interior_exterior_use |
| 244 painting-tools-accessories | Инструменты и аксессуары для покраски | painting_tools_accessories_naznachenie: список → несколько значений |
| 245 screws-self-tapping-screws | Шурупы и саморезы | dlina_mm → length_mm; screws_self_tapping_screws_material → fastener_material |
| 246 dowels-dowel-nails | Дюбели и дюбель-гвозди | dlina_mm → length_mm; dowels_dowel_nails_material_osnovaniya: список → несколько значений |
| 247 screws-bolts | Винты и болты | dlina_mm → length_mm; screws_bolts_material → fastener_material; screws_bolts_pokrytie → fastener_coating |
| 248 nuts-washer | Гайки и шайбы | nuts_washer_material → fastener_material; nuts_washer_pokrytie → fastener_coating |
| 249 nails-threaded-rods | Гвозди и строительные шпильки | dlina_mm → length_mm; nails_threaded_rods_material → fastener_material |
| 250 rivets-anchors | Заклёпки и анкеры | dlina_mm → length_mm; rivets_anchors_material_osnovaniya_ili_soedineniya: список → несколько значений |
| 251 staples-stapler-consumables | Скобы и расходники для степлеров | shirina_mm → width_mm; staples_stapler_consumables_material → steel_aluminium_material |
| 252 fastener-sets | Наборы крепежа | fastener_sets_naznachenie: список → несколько значений; fastener_sets_material → fastener_material |
| 253 safety-glasses-face-shields-masks | Очки, щитки и маски | safety_glasses_face_shields_masks_naznachenie: список → несколько значений |
| 254 safety-helmets | Каски и шлемы | этап 8: safety_helmets_material.stekloplastik: kk «стеклопластик» → «шыныпластик»; safety_helmets_naznachenie: список → несколько значений |
| 255 gloves-workwear | Перчатки и спецодежда | gloves_workwear_naznachenie: список → несколько значений |
| 256 shovels-hand-inventory | Лопаты и ручной инвентарь | shovels_hand_inventory_naznachenie: список → несколько значений |
| 257 construction-wheelbarrows-trolleys | Строительные тачки и тележки | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері»; construction_wheelbarrows_trolleys_material → frame_material |
| 258 construction-vacuum-cleaners | Строительные пылесосы | moschnost_vt → power_w |
| 259 construction-lights-lighting | Фонари и освещение для стройки | moschnost_vt → power_w |
| 260 plastering-stations | Штукатурные станции | этап 8: razmery: kk «Өлшемдері, мм» → «Өлшемдері» |
| 261 hoists-winch | Подъёмники и лебёдки | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 262 concrete-mortar-mixers | Бетономешалки и растворосмесители | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 263 vibrators-vibrating-plates | Вибраторы и виброплиты | этап 8: razmer_plity_ili_bulavy: kk «Плита немесе булава өлшемі, мм» → «Плита немесе булава өлшемі» |
| 264 metalworking-machines | Станки для металла | metalworking_machines_naznachenie: список → несколько значений; metalworking_machines_pitanie → mains_voltage; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 265 woodworking-machines | Станки для дерева | woodworking_machines_naznachenie: список → несколько значений; woodworking_machines_pitanie → mains_voltage |
| 266 sandblasting-machines | Пескоструйные аппараты | без изменений |
| 267 construction-scales-crushers | Строительные весы и дробилки | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 268 flexible-roof-tiles | Гибкая черепица | без изменений |
| 269 roll-roofing-materials | Рулонная кровля | без изменений |
| 270 polycarbonate-accessories | Поликарбонат и комплектующие | tolschina_mm → thickness_mm |
| 271 roof-ventilation-accessories | Кровельная вентиляция и комплектующие | roof_ventilation_accessories_naznachenie: список → несколько значений |
| 272 facade-panels-decor | Фасадные панели и декор | facade_panels_decor_naznachenie: список → несколько значений |
| 273 paving-slabs-cobblestones | Тротуарная плитка и брусчатка | tolschina_mm → thickness_mm |
| 274 geotextile | Геотекстиль | geotextile_naznachenie: список → несколько значений |
| 275 gates-wickets | Ворота и калитки | gates_wickets_material → steel_aluminium_material; gates_wickets_pokrytie → metal_coating |
| 276 fences-railings | Ограждения и заборы | fences_railings_pokrytie → metal_coating |
| 277 gate-automation-locks-accessories | Автоматика, замки и комплектующие ворот | без изменений |
| 278 metal-tile | Металлочерепица | dlina_mm → length_mm |
| 279 profiled-sheet | Профнастил | dlina_mm → length_mm; profiled_sheet_naznachenie: список → несколько значений |
| 280 video-surveillance-systems | Системы видеонаблюдения | без изменений |
| 281 intercoms-accessories | Домофоны и аксессуары | без изменений |
| 282 access-control-systems | Системы контроля и управления доступом | без изменений |
| 283 security-fire-alarm-systems | Охранно-пожарная сигнализация | без изменений |
| 284 safes-sealing-equipment | Сейфы и средства опломбирования | этап 8: gabarity_ili_razmer_plomby: kk «Габариттері немесе пломба өлшемі, мм» → «Габариттері немесе пломба өлшемі»; safes_sealing_equipment_naznachenie: список → несколько значений |
| 285 sauna-stoves | Банные печи | sauna_stoves_vid_topliva → fuel_type; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 286 sauna-bath-doors | Двери для бани и сауны | без изменений |
| 287 bathing-tubs-phyto-barrels | Купели и фитобочки | без изменений |
| 288 sauna-heaters-stove-accessories | Каменки и комплектующие для печей | без изменений |
| 289 road-signs | Дорожные знаки | без изменений |
| 290 road-barriers | Дорожные ограждения | road_barriers_naznachenie: список → несколько значений; road_barriers_pokrytie → metal_coating |
| 291 road-marking-materials | Материалы для дорожной разметки | road_marking_materials_naznachenie: список → несколько значений |
| 292 asphalt-mixes | Асфальт и асфальтобетонные смеси | asphalt_mixes_naznachenie: список → несколько значений; asphalt_mixes_forma_postavki → bulk_delivery_form |
| 293 road-curbs | Дорожные бордюры | без изменений |
| 294 drainage-channels | Водоотводные лотки | без изменений |
| 295 geogrids-geomaterials | Геосетки и геоматериалы | geogrids_geomaterials_naznachenie: список → несколько значений |
| 296 road-construction-equipment | Оборудование для дорожного строительства | road_construction_equipment_naznachenie: список → несколько значений; этап 8: gabarity: kk «Габариттері, мм» → «Габариттері» |
| 298 decorative-stone | Декоративный камень | этап 8: fraktsiya_ili_razmer: ru «Фракция или размер» → «Фракция или размер, мм»; decorative_stone_naznachenie: список → несколько значений |
| 299 landscaping-materials | Материалы для озеленения | landscaping_materials_naznachenie: список → несколько значений |
| 300 irrigation-systems | Системы полива | irrigation_systems_naznachenie: список → несколько значений |
| 301 outdoor-lighting | Наружное освещение | moschnost_vt → power_w |
| 302 garden-fencing | Садовые ограждения | garden_fencing_pokrytie → metal_coating |
| 303 decorative-fountains | Декоративные фонтаны | без изменений |
| 304 outdoor-improvement-elements | Элементы благоустройства | этап 8: gabarity: kk «Габариттері, мм» → «Габариттері»; outdoor_improvement_elements_naznachenie: список → несколько значений; outdoor_improvement_elements_pokrytie → metal_coating |
| 305 formwork-panel-modular | Щитовая и модульная опалубка | formwork_panel_modular_naznachenie: список → несколько значений |
| 306 formwork-slab | Опалубка перекрытий | без изменений |
| 307 formwork-props-beams | Стойки, балки и треноги | без изменений |
| 308 formwork-ties-accessories | Замки, стяжки и крепления опалубки | formwork_ties_accessories_pokrytie → metal_coating |
| 309 scaffolding | Строительные леса | этап 8: vysota_sistemy_po_pasportu_m: ru «Высота системы по паспорту» → «Максимальная высота системы по паспорту»; этап 8: vysota_sistemy_po_pasportu_m: kk «Жүйе биіктігі (паспорт бойынша)» → «Жүйенің паспорт бойынша максималды биіктігі»; этап 8: добавлено поле konfiguratsii_i_ogranicheniya_po_pasportu |
| 310 scaffold-towers | Вышки-туры | без изменений |
| 311 scaffold-decks-components | Настилы и элементы строительных лесов | scaffold_decks_components_pokrytie → metal_coating |
