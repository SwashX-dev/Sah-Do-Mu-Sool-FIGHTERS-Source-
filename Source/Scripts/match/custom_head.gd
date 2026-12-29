extends "res://Scripts/match/custom_ink.gd"
## Three-quarter head, eye line y=0. The different jaw cuts all meet the
## temple and the ear at the same points, so glasses fit even a wide face.
const Hair = preload("res://Scripts/match/custom_hair.gd")
const JAW := {
	"pointed": "Q42 34 28 52Q24 57 18 54L-14 34L-22 21",
	"angular": "L40 37L33 52L17 53L-16 36L-23 20",
	"wide": "L43 41L37 50L11 52L-21 38L-25 19",
	"soft": "Q42 38 34 49Q29 56 15 51Q-13 42 -23 20",
}
const FACE := {"oval":Vector2.ONE,"round":Vector2(1.08,0.92),"tapered":Vector2(0.94,1.02),
	"square":Vector2(1.08,1.01),"long":Vector2(0.96,1.11)}
const BROW := {
	"straight":"M-13 -9Q-7 -15 0 -14L23 -10L21 -6L-3 -10Z",
	"arched":"M-14 -8Q-6 -20 4 -17L23 -9L20 -6L1 -13Q-5 -14 -14 -8",
	"bold":"M-15 -8L-7 -17L4 -16L23 -11L24 -6L18 -5L-5 -12Z",
	"angled":"M-13 -11L-3 -18L20 -9L24 -11L21 -5L17 -5L-2 -13Z",
	"thin":"M-11 -10Q-4 -16 5 -14L22 -10L20 -8L3 -12Q-4 -14 -11 -10",
}
const EYE := {
	"almond":["M-4 -3Q6 -8 21 0Q7 7 -4 -3","M-9 -7L-4 -5Q7 -10 22 0Q3 -6 -3 -1Z",4.45],
	"bright":["M-5 -2Q4 -11 21 -1Q7 11 -5 -2","M-11 -6L-4 -5Q5 -12 22 -1Q7 -7 -3 0Z",5.85],
	"focused":["M-5 -4L19 2Q3 6 -5 -4","M-10 -8L-2 -6Q7 -6 21 3L1 -2L-5 -2Z",3.8],
	"soft":["M-6 0Q5 -9 20 -1Q9 7 -6 0","M-10 -4L-5 -3Q7 -10 21 -1Q7 -6 -5 1Z",4.5],
	"narrow":["M-6 -2Q4 -5 20 1Q6 5 -6 -2","M-12 -6L-4 -4Q4 -6 21 2Q5 -2 -4 -1Z",3.35],
}
const MOUTH := {
	"neutral":"M10 34Q20 30 30 32L37 34L28 34L22 33Z",
	"smile":"M8 29Q20 35 36 30Q26 36 13 33L10 34Z",
	"determined":"M8 36L16 31L28 31L37 35L25 33L13 35Z",
	"smirk":"M9 29L16 32L34 31Q20 36 12 32L9 33Z",
}


func face_scale() -> Vector2:
	var width := 0.96 if l.body == "feminine" else 1.04 if l.body == "masculine" else 1.0
	return FACE[l.face] * Vector2(width, 1.0)


func head() -> String:
	var cut: String = JAW[l.jaw]
	var s := p("s","M-23 20Q-53 6 -44 -25C-33 -71 31 -65 41 -34Q47 -23 43 -6L44 6L42 18"+cut+"Z",3.0)
	s += p("s1","M-37 -13Q-25 -51 26 -42L42 -21Q17 -35 -1 -23L6 -26L-11 -8L-10 8L-4 12L-14 11L-6 24L-18 21Z")
	s += p("s2","M-24 -24L-10 -31L-21 -14L-22 14L-31 6Z")
	s += p("s1","M-12 6L3 10L13 20L-4 14ZM1 37L18 48L33 47L29 51L17 51Z")
	s += p("s3","M-5 -16L6 -31L34 -34L40 -23L33 -22L22 -15L4 -19ZM-1 7L13 9L23 5L12 15ZM14 41L24 40L31 43L22 45Z")
	s += p("s2","M-8 -8L1 -12L22 -8L25 -2L22 2L15 -1ZM28 -7L40 -13L43 -9L36 -3L30 6Z")
	s += p("s1","M-8 -5L-3 6L9 8L14 6L2 4ZM35 2L42 1L40 9Z")
	s += eyes()
	s += p("b",BROW[l.brows],1.0)
	s += group(p("b",BROW[l.brows],1.3),"translate(40 -2) scale(-0.48 0.9)")
	s += nose()
	if l.freckles != "none":
		for i in (28 if l.freckles == "dense" else 12):
			s += dot("s2", -10 + posmod(i * 19,49), 8 + posmod(i * i + 2*i,9),0.52+0.23*(i%4))
	match l.detail:
		"cheek_tape":
			s += p("w","M-12 11L5 17L2 24L-15 18Z",1.1,"s2")+p("s3","M-9 13L0 16L-2 21L-11 18Z")
		"scar":
			s += p("r1","M-6 11L1 14L-2 11L10 18L4 16L6 19Z")+p("s4","M-6 11L0 12L6 16Z")
		"war_paint":
			s += p("t1","M-13 6L11 14L-9 11L2 19L-13 14ZM35 8L43 4L42 9L37 13Z")
		"beauty_mark":
			s += dot("i",0,10,1.5)
	s += p("s1","M14 36L24 39L31 36L30 39L24 41Z")
	if l.body == "feminine":
		s += p("r","M11 32L20 30L26 31L29 30L35 32L29 36L21 36Z")+p("r3","M21 34L29 34L25 35Z")
	s += p("i",MOUTH[l.mouth],0.75)
	s += p("s2","M18 38L25 37L31 38L24 39Z")
	s += beard()
	s += p("s","M-18 4C-22 -7 -38 -7 -36 7Q-31 24 -20 19L-18 16",2.5)
	s += p("s1","M-32 4Q-30 -4 -22 6L-26 11L-21 16L-28 15Z")
	s += p("s2","M-32 8Q-33 -2 -26 1L-22 5Q-32 1 -32 8M-24 6L-27 10L-23 14L-22 10Z")
	s += p("s4","M-35 6Q-36 -7 -25 -2Q-33 -1 -35 6")
	if earrings == "earrings":
		s += dot("none",-25,22,5,2.4,"t")
	if earrings != "":
		s += dot("t",-25,18,3.6,1.1)+dot("w",-26,17,1.4)
	s += Hair.forelock(self)
	s += glasses()
	return s


func eyes() -> String:
	var style: Array = EYE[l.eyes]
	var radius := float(style[2])
	var ink := p("w",style[0],1.2,"s2")
	var tall := 0.82 if l.eyes in ["narrow","focused"] else 0.96
	var iris := dot("e",10,-0.25,radius,1.1)
	iris += dot("e3",11,radius*0.44,radius*0.45)+dot("i",10,-0.5,radius*0.62)
	iris += dot("w",11.9,-1.4,1.18)
	ink += group(iris,"scale(1 %s)" % tall)
	ink += p("i",style[1],0.9)
	ink += p("s2","M-5 3L5 6L-1 6Z")
	if l.body == "feminine":
		ink += p("i","M-2 -3L-11 -9L-8 -4L-13 -5L-4 0Z")
	return group(ink,"translate(40 -0.7) scale(-0.51 0.87)") + ink


func nose() -> String:
	match l.nose:
		"button":
			return p("s1","M31 7L38 15L37 18L28 20L23 16Z")+p("s4","M29 13L35 14L37 16L31 16Z")+p("i","M26 17L31 18L27 20L24 18ZM37 18L40 15L32 8L38 15Z")
		"broad":
			return p("s1","M28 4L42 17L40 21L32 24L19 20L21 16Z")+p("s4","M24 15Q30 12 38 16L36 17L30 16Z")+p("i","M18 20L21 16L20 20L26 19L31 22L25 21L23 22ZM36 22L41 17L32 6L44 16L42 20Z")
		"angular":
			return p("s1","M28 0L46 18L35 25L23 20Z")+p("s3","M28 4L41 17L32 15Z")+p("i","M32 2L48 18L39 23L43 18ZM22 19L31 21L26 22Z",0.8)
	return p("s1","M30 2L42 17L35 22L24 20L27 15Z")+p("s4","M29 6L37 16L31 15Z")+p("i","M33 4L44 17L37 22L41 17ZM23 19L29 18L33 21L26 20Z",0.6)


func beard() -> String:
	var s := ""
	if l.beard in ["stubble","short_beard","full_beard"]:
		var edge := "L35 59L16 60L-21 40L-24 24" if l.beard == "full_beard" else "L34 52L19 55L-16 38L-21 29"
		var low := "v" if l.beard == "stubble" else "h1"
		s += p(low,"M-21 12L-12 22L-10 20L-5 32L5 34L13 42L28 41L38 39L42 26L42 39"+edge+"Z",1.4)
		for j in 13:
			var y := 26 + mini(j,8) * 2
			s += p("none","M%d %dl3 6" % [-15+j*4,y+(j%3)],1.1,"h3" if j%2 == 0 else "h2")
	if l.beard in ["goatee","full_beard"]:
		s += p("h","M11 39L18 45L27 43L31 45L37 40L37 52L30 59L28 55L24 61L10 52Z",1.8)
		s += p("h3","M13 43L20 53L16 51ZM24 46L27 54L28 48Z")
	if l.beard not in ["none","stubble"]:
		s += p("h","M4 33Q10 25 23 25L27 28L30 25L35 27L40 34L32 30L25 31L19 29L11 31L8 35L9 31Z",1.1)
	return s


func glasses() -> String:
	if l.glasses == "none":
		return ""
	var s := p("none","M-25 1L-8 -5M22 -3Q26 -6 30 -3",3.1)
	var left := "M-8 -6Q8 -10 22 -6L20 5Q12 13 -1 9L-6 6Z"
	var right := "M30 -6L47 -8L46 4Q43 10 33 7Z"
	if l.glasses == "round":
		left = "M-6 -1a14 13 0 1 0 28 0a14 13 0 1 0 -28 0"
		right = "M29 -2a9 12 0 1 0 18 0a9 12 0 1 0 -18 0"
	if l.glasses == "sport":
		left = "M-10 -8L24 -5L19 5L1 6Z"
		right = "M29 -5L47 -9L44 3L34 5Z"
	s += p("none",left+right,3.0 if l.glasses != "sport" else 4.0)
	s += p("w","M-4 -4L4 -5L-3 -1ZM32 -4L37 -5L33 -2Z")+p("t","M-23 0L-10 -5L-10 -3Z")
	return s
