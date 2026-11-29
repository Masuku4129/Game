extends RefCounted
## Unified hand-painted woodland palette: deep forest ink, warm parchment, moss and ochre accents.
const TEXT := Color(0.96, 0.94, 0.86)
const TEXT_MUTED := Color(0.72, 0.76, 0.68)
const PANEL := Color(0.13, 0.17, 0.14, 0.97)
const PANEL_SOFT := Color(0.20, 0.25, 0.19, 0.98)
const PANEL_HOVER := Color(0.28, 0.34, 0.24, 0.99)
const PANEL_PRESSED := Color(0.34, 0.40, 0.28, 0.99)
const ACCENT := Color(0.83, 0.63, 0.32)
const ACCENT_HI := Color(0.98, 0.78, 0.43)
const BORDER := Color(0.48, 0.55, 0.37)
const GOOD := Color(0.62, 0.82, 0.48)
const DANGER := Color(0.88, 0.40, 0.28)
const BAR_BG := Color(0.08, 0.11, 0.09, 0.90)

## Подпись кнопки без обрезки: сначала уменьшаем шрифт (до min_fs), потом переносим по словам.
## avail_w — ширина под текст внутри кнопки. Вызывать при смене текста.
static func fit_button(b: Button, base_fs: int, min_fs: int, avail_w: float) -> void:
	var f: Font = b.get_theme_font("font")
	var fs := base_fs
	while fs > min_fs and f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail_w:
		fs -= 1
	var over: bool = f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > avail_w
	b.add_theme_font_size_override("font_size", fs)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if over else TextServer.AUTOWRAP_OFF
	b.clip_text = true   # кнопка не растёт за свои границы
