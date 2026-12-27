extends RefCounted
## 対戦の演出のつまみ（LAB の見出し「演出」）。卓（src/tag/table.gd）と見た目（src/tag/look2.gd）が、ここから読む。
## 値の置き場は src/tag/lab.gd（変えた値だけ user://settings.cfg の [lab2] に残る）。id は版をまたいで同じ意味で使う。
##   fx_speed 演出の速さ（登録は卓の _menu_boot＝UI-C の LAB の一覧。ここは読むだけ）
##   fx_hit_stop 当たりの止め／fx_king_shake 王の揺れ／fx_dmg_num ダメージの数字／fx_recent 直前の数手の欄／fx_unit_scale 盤の駒の大きさ
## 見出し「演出」の並び：先に登録した物から（試合のあとの板 over_view → 卓の art_live・fx_speed → ここの5つ）。
## 名前や見出しを変えたら tests/test_menu.gd を走らせる（LAB を開いた最初の見出しに art_live と fx_speed があるかを見ている）。

const Lab = preload("res://src/tag/lab.gd")
const GROUP := "演出"


## LAB へ登録する（起動のとき1回。卓の _menu_boot のあと。登録の前に読んでも、既定の値が返る）。
static func boot() -> void:
	Lab.reg("fx_hit_stop", "当たりの止め", 80.0, 0.0, 150.0, 10.0, GROUP, "ms")
	Lab.reg("fx_king_shake", "王の揺れ", 1.0, 0.0, 2.0, 0.1, GROUP, "×")
	Lab.reg_bool("fx_dmg_num", "ダメージの数字", true, GROUP)
	Lab.reg_bool("fx_recent", "直前の数手の欄", true, GROUP)
	Lab.reg("fx_unit_scale", "盤の駒の大きさ", 1.0, 0.8, 1.2, 0.05, GROUP, "×")


## 演出の速さ（×0.5〜2.0）。対戦中の −／＋ のキーと「≡」の板も、この値を変える（卓の _speed_step → Lab.nudge）。
static func speed() -> float:
	return clampf(float(Lab.val("fx_speed", 1.0)), 0.5, 2.0)


## 当たった瞬間に止める長さ（秒。演出の速さに掛かる）。
static func hit_stop() -> float:
	return clampf(float(Lab.val("fx_hit_stop", 80.0)), 0.0, 150.0) / 1000.0


static func king_shake() -> float:
	return clampf(float(Lab.val("fx_king_shake", 1.0)), 0.0, 2.0)


static func dmg_num() -> bool:
	return bool(Lab.val("fx_dmg_num", true))


static func recent_on() -> bool:
	return bool(Lab.val("fx_recent", true))


static func unit_scale() -> float:
	return clampf(float(Lab.val("fx_unit_scale", 1.0)), 0.8, 1.2)
