extends RefCounted
## The cap and fringe are one drawing with the face. The second drawing
## pivots at the occiput, leaving the hairline and temples firmly attached.
const Ink = preload("res://Scripts/match/custom_ink.gd")
const CURL := ["curly","short_curly","long_curly","afro","small_afro"]
const FALL := ["long_straight","long_wavy","long_curly","mullet","shaggy","ponytail","high_ponytail","braided"]
const CROWN := "M-35 12Q-60 -19 -35 -48C-11 -72 41 -64 45 -32"
const SHAG := "M-41 23Q-58 11 -54 -15L-61 -8Q-62 -43 -34 -49L-44 -54Q-6 -78 19 -60Q46 -63 53 -35"
const TAPER := "L-9 -11L-16 7Q-24 -11 -34 -2L-36 12Z"


static func forelock(a: Ink) -> String:
	var cut: String = a.l.hair
	var top := CROWN
	var grain := ""
	var glint := ""
	var ends := ""
	match cut:
		"short_straight":
			top += "L46 -15L38 -21L39 -12L21 -21L23 -13L7 -20L-4 -14"+TAPER
			grain = "M-41 -14Q-36 -54 16 -54Q-10 -49 -22 -30L-16 -45ZM-9 -28Q12 -56 36 -41L23 -42L37 -27Q9 -44 -9 -28"
			glint = "M-33 -31L-29 -41L-16 -49L-23 -40L-18 -43Z"
			ends = "M-11 -13L-18 1L-21 -7ZM9 -31L21 -22L21 -17Z"
		"short_messy", "medium_messy", "shaggy", "mullet":
			if cut == "short_messy":
				top = "M-36 15L-48 -5L-44 -6L-58 -20L-47 -20L-46 -47L-38 -41L-28 -60L-18 -53L6 -69L6 -60Q46 -66 52 -30"
			elif cut == "mullet":
				top = "M-48 19L-52 -16Q-50 -46 -29 -47L-36 -54Q-6 -71 16 -59Q58 -70 50 -21"
			else:
				top = SHAG
			if cut == "shaggy":
				top += "Q65 -11 55 9L46 -12L34 0L37 -21L13 -6L15 -19L-4 2L-4 -12L-15 19L-21 0L-34 7L-37 24Z"
			else:
				top += "Q61 -21 58 -11L48 -22L45 -6L32 -24L25 -12L26 -24L2 -12L7 -26L-9 -13"+TAPER
			grain = "M-48 -12L-37 -33L-41 -22Q-27 -53 10 -57L-10 -47L-3 -47L-29 -25L-22 -36ZM-17 -20Q10 -59 39 -44L26 -44Q46 -35 48 -16L31 -38L25 -28L22 -37L7 -25L13 -38Z"
			glint = "M-36 -38L-16 -54L-22 -45L-12 -48ZM7 -44L20 -49L29 -46L23 -44Z"
			ends = "M-32 -20L-23 -9L-16 1L-16 -18L-21 -14L-18 -23ZM3 -15L20 -28L13 -30ZM32 -27L43 -12L40 -24Z"
		"long_straight","long_wavy","side_part","side_swept","middle_part":
			var middle := cut in ["middle_part","long_straight"]
			top = "M-39 24Q-61 -8 -40 -45Q-24 -68 12 -58Q46 -66 51 -35"
			if middle:
				top += "Q56 -12 50 -4Q28 -17 17 -40Q10 -22 -11 -15L-19 6L-23 -6L-35 1Z"
				grain = "M-47 4Q-44 -52 9 -53Q-14 -46 -24 -33L-5 -46Q-20 -26 -35 -22ZM20 -53Q45 -54 49 -17L34 -39L39 -24Z"
				glint = "M-38 -26Q-26 -48 0 -50L-19 -40L-16 -40ZM29 -47L38 -45L43 -35Z"
				ends = "M-28 -23L-21 -7L-17 -20L1 -33ZM31 -35L49 -9L43 -24Z"
			else:
				top += "Q54 -23 45 -17L39 -35Q21 -17 -2 -19L3 -22L-11 -16"+TAPER
				grain = "M-47 -8Q-37 -47 20 -55L-1 -43Q20 -55 38 -46Q25 -47 19 -38L32 -40Q12 -22 -17 -22L6 -33L-20 -26L-7 -37ZM39 -43L48 -27L47 -39Z"
				glint = "M-33 -28Q-16 -48 17 -51L-1 -45L5 -45L-16 -36L-9 -42Z"
				ends = "M-35 -20L-20 -8L-16 2L-15 -17L0 -24L-22 -17Z"
			if cut == "side_swept":
				top += "M31 -45Q56 -16 6 -3L13 -13L-11 -11L14 -32Z"
				grain += "M32 -41Q38 -15 10 -7L22 -19L1 -15Z"
			if cut in ["long_straight","long_wavy"]:
				top += "M-23 -23Q-25 8 -42 43Q-33 -1 -39 -12Z"
				ends += "M-33 -12L-41 38L-28 8Z"
		"spiked":
			top = "M-37 17L-60 4L-47 -2L-70 -18L-49 -20L-67 -45L-39 -38L-47 -66L-18 -51L-6 -79L3 -56L29 -81L23 -59L58 -69L40 -46L68 -40L45 -32L51 -13L33 -28L27 -16L25 -30L11 -23L13 -32L-6 -23"+TAPER
			grain = "M-45 -15L-57 -35L-30 -30L-39 -55L-10 -42L-6 -66L1 -43L23 -70L12 -38L-3 -31L1 -39L-24 -22L-19 -34ZM18 -38L48 -62L34 -42L53 -40L33 -35Z"
			glint = "M-33 -49L-18 -39L-24 -39ZM5 -44L20 -65L12 -48Z"
			ends = "M-38 -44L-61 -42L-44 -29ZM-16 -51L-6 -73L-7 -52ZM7 -52L26 -76L17 -52ZM28 -57L54 -66L35 -48Z"
		"slicked_back", "ponytail", "high_ponytail", "braided", "bun":
			if cut == "slicked_back":
				top = "M-33 16L-55 7L-45 0L-67 -9L-53 -17L-70 -25Q-30 -69 26 -62Q50 -60 45 -35"
			top += "Q37 -41 17 -34L9 -38L-10 -23L-15 4Q-22 -9 -34 -2Z"
			grain = "M-42 -17Q-33 -56 28 -54Q-6 -50 -18 -33L-6 -40ZM-41 -7Q-25 -13 1 -39L-8 -36L-21 -21ZM-20 -33Q-10 -52 37 -46L21 -41L26 -45Z"
			glint = "M-36 -29Q-14 -53 7 -52L-10 -47L-7 -48L-25 -38L-20 -43Z"
			ends = "M-45 -13L-32 -16L-40 -9L-30 -10L-35 5ZM-32 -36L-16 -46L-28 -31Z"
		"buzz_cut","crew_cut":
			if cut == "crew_cut":
				top = "M-34 14L-45 -10L-43 -43L-27 -59L37 -58L47 -40"
			top += "L39 -30L5 -32L-15 -17L-16 4L-22 -6L-36 -1Z"
			grain = "M-43 -16Q-32 -49 10 -53L-14 -45L-4 -44L-21 -34L-16 -41Z"
			glint = "M-31 -37L-21 -46L-26 -39Z"
			ends = "M-30 -15L-18 1L-17 -17L-21 -12Z"
			for j in 55:
				glint += "M%d %dl1 -2l1 1Z" % [-34+posmod(j*17,64),-36-posmod(j*j+3*j,10)]
		"textured_fringe":
			top = "M-35 9L-49 -11Q-53 -44 -23 -49Q-10 -62 10 -56Q42 -65 48 -40Q62 -24 44 -10L41 -19Q33 -8 20 -10L26 -22Q12 -8 -3 -13L4 -23L-10 -14"+TAPER
			grain = "M-40 -23L-29 -41L-31 -33L-19 -44L-14 -40L11 -52L-8 -36L-3 -36L-22 -27L-21 -33Z"
			for j in 5:
				var x := -16+j*14
				grain += "M%d %dq9 11 -10 19q13 -3 14 -15Z" % [x,-43+(j*j)%7]
				ends += "M%d %dl8 -7l-1 6l-12 6Z" % [x,-25+posmod(j*3,5)]
			glint = "M-25 -42L-11 -51L-16 -44L-8 -48L-15 -41Z"
		_:
			if cut in CURL:
				return curls(a,cut) + band(a)
			return band(a)
	var s := a.p("h",top,3.2)
	s += a.p("h2","M-37 -1L-43 -17L-34 -11L-37 -24L-19 -13L-19 -7L-15 -13L-17 2L-25 -5Z")
	s += a.p("h3",grain)
	s += a.p("u3" if a.l.highlights == "streaks" else "h4",glint,0.6,"h3")
	s += a.p("u" if a.l.highlights == "tips" else "z",ends)
	s += a.p("none","M-40 -21Q-37 -43 -12 -51M-33 -23Q-21 -45 4 -50",1.3,"h1")
	if cut == "long_wavy":
		s += a.p("h","M-6 -32C-36 -15 3 -5 -17 18Q-5 2 -20 -7Q-25 -24 -6 -32",1.6)
	return s + band(a)


static func curls(a: Ink, cut: String) -> String:
	var afro := cut in ["afro","small_afro"]
	var w := 64.0 if cut == "afro" else (44.0 if cut == "short_curly" else 53.0)
	var ry := w * (0.98 if afro else 0.72)
	var s := a.p("h1",CROWN + "L39 -19Q16 -24 -7 -16" + TAPER,2.5)
	var outline := ""
	var inside := ""
	if afro:
		# A continuous, rounded mass underneath the smaller curled tips.
		s = a.p("h","M-35 14Q-65 30 -65 -21Q-68 -84 -3 -86Q64 -89 56 -19Q44 -26 20 -23Q-9 -25 -15 3Q-30 -12 -35 14",3.4)
		if cut == "small_afro":
			s = a.group(s,"scale(0.85)")
		for k in 6:
			var xy := Vector2(-w+2+k*4,-20+k*7)
			outline += a.dot("h1",xy.x,xy.y,11,4.0)
			inside += a.dot("h1",xy.x,xy.y,11)
	for j in 27:
		var t := lerpf(2.89,6.4 if afro else 6.55,j/26.0)
		var at := Vector2(-4+cos(t)*w,-23+sin(t)*ry)
		var r := w*(0.21 + 0.043*sin(13.2*j))
		outline += a.dot("h",at.x,at.y,r,5.0)
		inside += a.dot("h",at.x,at.y,r)
	s += outline + inside
	for j in 37:
		var t := (j%13)*0.30 + 2.86
		var at := Vector2(-4,-24) + Vector2(cos(t)*w,sin(t)*ry)*(1.02-0.26*floorf(j/13.0))
		var col := "z"
		if a.l.highlights == "tips" and j < 13:
			col = "u"
		elif a.l.highlights == "streaks" and j%4 == 1:
			col = "u3"
		elif j%3 != 0:
			col = "h3"
		var lock := a.p(col,"M-10 3Q-9 -10 4 -7Q-4 -7 -5 1Q-2 -4 6 -2Q-4 -2 -6 6Z")
		lock += a.p("h2","M-6 8Q9 12 8 -4Q5 6 -2 2L3 5Z")
		s += a.group(lock,"translate(%s %s) rotate(%s) scale(%s)" % [at.x,at.y,21*j,w*0.018 if afro else w*0.022])
	if not afro:
		s += a.p("h","M-7 -32Q7 -24 -1 -12Q14 -16 13 -27Q25 -19 20 -10Q30 -9 33 -24Q41 -22 40 -11Q53 -25 44 -35",2.0)
	return s


static func band(a: Ink) -> String:
	if a.l.headband == "none":
		return ""
	var wide: bool = a.l.headband == "wide"
	var s := a.p("a","M-44 -13Q-8 -27 44 -28L46 -17Q17 -20 -42 -4Z",2.1)
	if wide:
		s += a.p("a","M-44 -11L-46 -22Q-4 -35 43 -37L45 -27Q1 -26 -44 -11")
	s += a.p("t","M-42 -9L-23 -16Q12 -23 45 -20Q5 -23 -42 -7Z")
	s += a.p("a3","M-38 -14Q0 -26 36 -26L-9 -21Z")
	return s


static func back(a: Ink) -> String:
	var cut: String = a.l.hair
	var s := ""
	var c := "u" if a.l.highlights == "tips" else "z"
	var light := "u3" if a.l.highlights == "streaks" else "h3"
	match cut:
		"ponytail","high_ponytail":
			var lift := "translate(0 -30) rotate(13 -44 -7)" if cut == "high_ponytail" else ""
			s = a.p("h1","M-31 0C-91 -36 -73 56 -105 94L-88 83L-103 115C-46 93 -74 42 -32 13Z",3.0)
			s += a.p("h","M-43 0Q-73 -2 -72 47Q-63 24 -61 23L-83 84Q-68 64 -62 50Q-72 81 -94 99Q-57 89 -55 38L-39 9Z")
			s += a.p(light,"M-51 0Q-74 2 -68 39L-66 20L-64 24L-62 14Q-59 10 -51 10Z")
			s += a.p(c,"M-99 89L-80 58L-84 76L-69 55L-83 86L-71 76L-98 109L-85 79Z")
			s += a.p("t","M-44 -7L-31 -5L-34 13L-48 11Z",2.2)
			if lift != "":
				s = a.group(s,lift)
		"bun":
			s = a.dot("h1",-34,-53,25.0,3.0)
			s += a.p("h","M-53 -41Q-65 -74 -32 -75L-13 -65L-38 -45Z")
			s += a.p(light,"M-56 -50Q-55 -74 -26 -73Q-50 -66 -47 -55Q-42 -68 -23 -67Q-42 -62 -45 -47Z")
			s += a.p("t","M-51 -48L-22 -62L-17 -57L-45 -35Z",2.2)
		"long_straight","mullet","shaggy":
			s = a.p("h1","M-34 -36Q-55 -11 -53 42L-70 119L-58 97L-61 140L-39 113L-41 131L-15 78L4 118L16 103L38 135L34 113L52 129L42 38L41 -23Z",3.0)
			s += a.p("h","M-47 15L-65 109L-52 86L-57 129L-31 55L-38 116L-23 24ZM29 31L49 120L42 33Z")
			s += a.p(light,"M-48 23L-57 80L-48 51L-40 41L-46 46L-41 25ZM34 39L45 85L40 43Z")
			s += a.p(c,"M-59 130L-44 75L-46 102L-33 84ZM39 95L50 122L47 90Z")
			s += a.p("none","M-41 4Q-49 66 -72 104M39 -4Q58 91 48 110",1.8,"h1")
			s += a.p(light,"M-54 68L-50 38L-49 52L-42 19L-46 50ZM27 21L40 79L29 57Z")
			if cut != "long_straight":
				s = a.group(s,"scale(1 0.53)" if cut == "mullet" else "scale(0.88 0.32)")
		"long_wavy","long_curly":
			for j in 2:
				var lock := a.p("h1","M-12 -35C-80 5 -33 51 -75 85Q-91 116 -61 110L-74 137C-26 118 -45 97 -21 70L-2 58Z",3.0)
				lock += a.p(light,"M-38 -12C-65 40 -27 41 -71 94Q-41 80 -42 38L-37 65Q-40 37 -45 23Z")
				lock += a.p(c,"M-67 125Q-39 96 -72 105Q-52 80 -52 88L-61 95Q-32 95 -67 125")
				if cut == "long_curly":
					for k in 9:
						var x := -48.0+sin(k*2.2)*6.0-k*2.5
						var curl := a.p("h","M8 -15Q-9 -25 -17 -8Q-25 4 -7 18Q14 25 14 3Q27 -10 8 -15",2.0)
						curl += a.p("h2","M-17 3Q-2 22 15 -3Q15 13 3 16L7 12Q-6 20 -17 3")
						curl += a.p(light if k < 7 else c,"M-16 4Q-16 -18 10 -10Q-6 -6 -6 2L0 0L-8 9Q-10 3 -6 -4Z")
						lock += a.group(curl,"translate(%s %s) rotate(%s)" % [x,k*13,35*sin(k)])
				s += lock if j == 0 else a.group(lock,"scale(-0.86 0.88)")
		"braided":
			for j in range(11,-1,-1):
				var link := a.p("h","M-2 -13Q20 -4 8 11L-4 16Q-21 -5 -2 -13",2.3)
				link += a.p(light if j < 9 else c,"M-8 -6Q6 -2 5 10L0 4L0 7Z")
				s += a.group(link,"translate(%d %d) scale(%d 1)" % [-40-mini(68,9*j),12*j-6,1 if j%2 else -1])
			s += a.p("t","M-116 116L-96 124L-100 131L-120 123Z",2.4)
	if a.l.headband == "tied" and cut == "braided":
		s += a.p("a","M-38 -21Q-87 -33 -110 -13L-91 -9L-43 -10Q-71 1 -79 26L-62 19L-33 -8Z",2.3)
		s += a.p("t","M-95 -15L-58 -19L-80 -12ZM-70 16L-55 1L-64 13Z")
	elif a.l.headband == "tied":
		s += a.p("a","M-36 -19Q-67 -15 -109 40L-76 28L-40 -5Q-69 26 -65 64L-55 57L-41 21L-30 -8Z",2.3)
		s += a.p("t","M-62 50L-53 26L-58 49ZM-90 26L-58 1L-76 20Z")
	return s
