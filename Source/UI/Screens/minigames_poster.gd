extends BaseButton
## Painted arena crop and cutout fighter. A focused card also previews its rules.
const T := preload("res://UI/theme/ui_theme.gd")
const Game := preload("res://Scripts/minigames/round.gd")
const HEROES := ["kyle","natalie","jovanni","noel"]
const SUB := ["ZONE CONTROL","TEAM SURVIVAL","LAST ONE UP","RING OUT"]
var index := 0
var selected := false
var _scenery: Array[Texture2D] = []
var _hero: Texture2D
var _lift := 0.0
var _still := false


func setup(mode_index: int) -> void:
	index = mode_index
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var dir := Content.arena_dir(Game.ARENAS[index])
	# The original dojo ships its individual scenic layers without a thumbnail.
	for art: String in (["sky","far","mid","near"] if index==0 else ["thumbnail"]):
		var layer := T.art(dir+"/"+art+".webp")
		if layer:
			_scenery.append(layer)
	_hero = T.portrait(HEROES[index],"select")
	_still = T.reduced_motion()
	mouse_entered.connect(grab_focus)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	tooltip_text = Game.TITLES[index]


func _process(delta: float) -> void:
	var target := float(selected)
	if not is_equal_approx(target,_lift):
		_lift = target if _still else move_toward(_lift,target,delta*6)
		queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO,size)
	var h := size.y-106
	var plate := Rect2(0,0,size.x,h)
	draw_rect(box,T.INK_3)
	for layer in _scenery:
		var src := layer.get_size()
		var width := minf(src.x, src.y*size.x/h)
		draw_texture_rect_region(layer,plate,Rect2((src.x-width)*0.5,0,width,src.y),Color.WHITE)
	draw_rect(plate,Color(T.INK,0.37-0.22*_lift))
	if _hero:
		var aspect := float(_hero.get_width())/_hero.get_height()
		var scale_y := minf(h-4,(size.x-10)/aspect)
		var w := scale_y*aspect
		draw_texture_rect(_hero,Rect2((size.x-w)*0.5,h-scale_y-4*_lift,w,scale_y),false)
	for i in 24:
		draw_rect(Rect2(0,h-96+i*4,size.x,4),Color(T.INK,i*i/680.0))
	draw_rect(Rect2(0,0,66,54),T.RED if selected else T.INK)
	draw_string(T.font(&"num"),Vector2(0,40),"%02d" % (index+1),HORIZONTAL_ALIGNMENT_CENTER,66,37,T.PAPER)
	draw_rect(Rect2(0,h,size.x,106),T.RED if selected else T.INK_3)
	draw_string(T.font(&"display"),Vector2(20,h+46),Game.TITLES[index].to_upper(),HORIZONTAL_ALIGNMENT_LEFT,size.x-30,39,T.PAPER)
	draw_string(T.font(&"strong"),Vector2(21,h+80),SUB[index],HORIZONTAL_ALIGNMENT_LEFT,size.x-30,20,T.PAPER if selected else T.PAPER_DIM)
	draw_rect(box.grow(-1.0),T.PAPER if has_focus() else T.RED_HOT if selected else T.LINE, false,3.0 if selected else 1.0)
	if has_focus():
		T.draw_focus(self,box)
