extends "res://Scripts/match/custom_head.gd"
## Each garment is drawn on the same bent limb and torso anchors. Coordinates
## run down a limb, and up the jacket from the belt knot. Seams overlap the
## adjacent piece so the joint remains covered through a fully folded guard.

func crest(x: int, y: int, scale_by := 1.0) -> String:
	var s := dot("w",0,0,17.0,1.8)+dot("none",0,0,14.0,1.5)
	s += dot("blue",0,0,10.0)
	s += p("red","M-10 0A10 10 0 0 1 10 0Q6 11 0 0Q-5 -10 -10 0")
	s += p("none","M-12 -6L-7 -11M10 8L7 11M-10 7L-7 10M9 -8L7 -10",1.5)
	return group(s,"translate(%d %d) scale(%s)" % [x,y,scale_by])


func jacket(back := false) -> String:
	var cut: String = l.uniform
	var wrap := cut in ["traditional","sleeveless"]
	var s := p("p","M-67 -169L-29 -187L20 -194L68 -172Q86 -152 82 -113L68 -74L72 -58L66 -47L69 -30L60 -14L83 38L19 45L-1 34L-12 45L-87 35L-66 -12L-74 -26L-70 -42L-76 -56L-70 -71L-85 -125Q-86 -157 -67 -169Z",4.5)
	s += p("p1","M-68 -159L-47 -132L-34 -83L-14 -78L8 -85L-37 -58L19 -65L-8 -38L63 -61L66 -46L28 -21L60 -22L59 -4L-63 -6L-73 -26L-44 -22L-67 -44L-72 -55L-66 -80Z")
	s += p("p2","M-76 -143L-59 -118L-61 -108L-41 -75L-67 -90ZM-71 -69L-28 -62L-59 -57L-34 -36L-66 -47ZM-65 -31L8 -18L44 -34L33 -19L61 -25L57 -7L-57 -10ZM67 -130L80 -117L62 -70L29 -64L62 -84L39 -80L63 -95Z")
	s += p("p3","M-78 -135Q-76 -164 -34 -179L-64 -152L-62 -135ZM-49 -97L-10 -86L19 -104L39 -100L-10 -75ZM-25 -48L8 -56L-3 -50L53 -76L18 -52L21 -49L2 -41ZM35 -172L65 -168L76 -147L55 -155Z")
	s += p("p4","M-81 -139L-75 -158L-59 -169L-71 -155ZM56 -170L67 -163L72 -155Z")
	s += p("p1","M-64 -11L-83 33L-16 42L-29 29L0 33L16 39L77 36L63 -4Z")
	s += p("p2","M-64 -1L-79 30L-40 0L-50 25L-3 10L3 31L4 3L69 22L56 -7Z")
	s += p("p3","M-51 28L-18 9L-33 26L-12 33ZM5 14L46 16L66 30L38 22Z")
	s += p("none","M-80 28L-14 38L-1 29L23 39L75 32",2.6,"t")
	s += Gear.custom_stitch(self)
	# Throat continues behind the jaw on leans and salutes.
	s += p("s","M-30 -243L25 -240L27 -192L54 -174L24 -144L-48 -175L-28 -197Z",3.2)
	s += p("s1","M-28 -234L23 -227L24 -203L12 -180L22 -156L-16 -176L-24 -215Z")
	s += p("s2","M-26 -226L24 -227L24 -204L7 -197L-8 -200Z")
	s += p("s3","M-23 -206L-5 -177L6 -167L-27 -190ZM20 -186L23 -176L38 -171L31 -167Z")
	if back:
		s += p("a","M-51 -180L-33 -193L29 -194L54 -175Q-4 -161 -51 -180",3.0)
		if l.logo == "back":
			s += crest(0,-120,2.05)
	elif wrap:
		s += p("a","M-32 -197L19 -142L45 -186L50 -158L12 -95L-55 -175Z",3.0)
		s += p("a1","M-37 -184L11 -126L22 -138L-30 -194ZM50 -166L38 -143L45 -146L14 -104L15 -124Z")
		s += p("p1","M-32 -201L20 -134L13 -109L-51 -181Z",3.0)
		s += p("p","M41 -194L56 -175L-36 -26L-56 -34Z",3.0)
		s += p("none","M-30 -192L14 -131M46 -184L-45 -35",4.5,"t")
		s += p("none","M53 -175L-36 -33M-44 -181L11 -115",1.4,"p4")
		s += p("p2","M-49 -42L-23 -29L10 -43L-4 -32L32 -37L-3 -18L-41 -22Z")
	elif cut == "hoodie":
		s += p("p1","M-45 -202Q-91 -205 -98 -172Q-100 -145 -67 -149L-37 -141L3 -121L55 -152Q83 -156 53 -190L31 -194L22 -156L-22 -164Z",4.2)
		s += p("a","M-83 -176Q-78 -193 -49 -195L18 -140L-40 -160L-19 -147ZM32 -190L52 -177L29 -144L41 -174Z")
		s += p("p3","M-93 -170Q-88 -201 -50 -198L-73 -190ZM-70 -161L-8 -141L-28 -142Z")
		s += p("none","M-14 -139L-12 -85M34 -148L40 -105",4.5,"a")
		for point: Vector2 in [Vector2(-14,-139),Vector2(34,-148),Vector2(-12,-85),Vector2(40,-105)]:
			s += dot("t",point.x,point.y,4.0,1.6)
	elif cut == "athletic_jacket":
		s += p("a","M-56 -177L-51 -207L-19 -202L16 -152L42 -206L55 -203L61 -172L25 -133L20 -18L7 -14L10 -134Z",3.0)
		s += p("a2","M-48 -201L-21 -197L16 -150L4 -151ZM51 -199L25 -146L45 -161Z")
		s += p("none","M-52 -185L11 -139L9 -23M56 -190L22 -139L19 -25",3.4,"t")
		s += p("t","M11 -140L24 -140L21 -119L10 -120Z",1.6)
		s += p("none","M-47 -84L-31 -41M63 -83L42 -44",4.5,"a")
	else:
		if cut == "tank_top":
			s += p("s","M-31 -185Q20 -103 45 -180L23 -187Z")
			s += p("none","M-34 -186Q18 -98 48 -178",9.0,"a")
			s += p("none","M-34 -188Q18 -105 47 -181",2.6,"t")
			s += p("a","M-63 -170Q-72 -102 -43 -54L-58 -18L-69 -33L-65 -54L-81 -129Z")
		else:
			s += p("a","M-36 -183Q3 -153 43 -187L51 -178Q10 -139 -44 -176Z",2.6)
			s += p("none","M-36 -181Q1 -149 44 -182",2.5,"t")
			s += p("a","M-78 -139L-47 -91L-52 -39L-62 -28L-62 -73Z")
	if not back:
		if l.necklace != "none":
			s += p("none","M-26 -189Q-17 -145 4 -125Q30 -150 33 -187",3.0)
			if l.necklace == "pendant":
				s += p("t","M4 -130L14 -118L4 -105L-6 -118Z",2.4)+dot("w",4,-120,2.5)
		if l.logo == "chest":
			s += crest(46,-118,0.9)
	if motif:
		s += p("t","M-71 21L-65 11L-36 20L-22 16L-13 28L-43 23L-52 28Z")
		for j in 2+motif%4:
			s += group(p("t","M0 0L9 -5L6 2L-2 6Z"),"translate(%d 26)" % [16+10*j])
	return s + sash()


func sash() -> String:
	var s := p("k","M-66 -17Q-4 -11 64 -16L65 11Q-1 17 -68 10Z",3.4)
	s += p("k1","M-65 -9L61 -4L62 9L23 11L33 4L-63 7Z")
	s += p("none","M-62 -12Q-12 -7 60 -12M-63 6L-10 10L59 7",1.6,"k3")
	s += p("k1","M-20 -8L-3 -16L16 -10L13 9L-4 16L-15 11Z",3.0)
	s += p("k","M-19 8L6 -16L17 -11L-5 14Z",2.1)
	return s+p("k4","M-16 7L4 -12L10 -12Z")


func thigh() -> String:
	var s := p("n","M-47 -12Q-42 -48 6 -46Q45 -43 49 -6L52 85L45 107L51 128L43 162L33 180L-38 168L-56 130L-51 106Z",4.0)
	s += p("n1","M-41 11L7 44L-14 18L39 53L44 89L20 85L41 102L30 110L46 142L-39 158L-51 130L-48 111L-26 128Z")
	s += p("n2","M-44 15L-29 90L-11 102L-23 72L0 93ZM-31 102L32 124L44 151L3 144L12 133ZM6 23L42 51L46 81L35 55Z")
	s += p("n3","M-37 25L18 61L-29 44L-25 55ZM-26 74L5 104L21 105L33 113L-1 105ZM38 46L44 80L40 76Z")
	return s+p("none","M-42 36L-45 97L-40 121",3.0,"a")


func shin() -> String:
	var s := p("n","M-44 -14Q-26 -43 21 -34L43 -24L45 5L52 27L42 49L44 82L37 122L42 143Q23 153 -40 146L-45 131L-41 111L-48 92L-49 38L-57 20Z",4.0)
	s += p("n1","M-43 -7L15 -22L-38 26L25 10L-8 49L38 30L27 97L36 116L13 117L35 141L-36 140L-42 130L-33 99L-45 71Z")
	s += p("n2","M-48 16L14 -11L-21 19L-17 12ZM13 37L5 65L37 47L26 105L5 89L-27 117L-9 87L-36 102L-12 72L-39 82ZM-36 120L2 108L-17 122L22 129L-27 128Z")
	s += p("n3","M-40 -10L-18 -27L18 -30L-5 -25ZM-39 37L-4 22L-28 44L-28 61L-42 81ZM21 11L41 1L46 22L36 20Z")
	s += p("none","M-34 135L35 139M-36 24L-33 90L-28 126",3.5,"a")
	return s+p("t","M-27 127L-21 112L-17 128ZM-13 127L-7 118L-4 128Z")


func shoe() -> String:
	var s := p("f","M-21 -26L16 -29L21 -5L42 9Q70 10 70 25L60 32L-25 32L-29 16L-20 0Z",4.0)
	s += p("f1","M-23 6L20 15L39 6L31 18L61 22L67 20L67 26L-23 30Z")
	s += p("f2","M-21 5L-6 7L-17 16L-25 15ZM-25 24Q28 30 67 21L60 31L-23 31Z")
	s += p("t","M-11 17L2 4L16 1L4 13L23 4L20 12L7 18Z",1.1)
	s += p("none","M15 -6L4 -1M24 -1L16 4M31 4L26 9M-23 24L23 25L61 23",2.8,"f4")
	return s+p("f4","M38 10L56 14L61 18L39 15Z")


func bare() -> bool:
	return l.uniform in ["tank_top","sleeveless"]


func covered(side: String) -> bool:
	return l.sleeves in ["both",side]


func upper(side: String) -> String:
	var skin := "a" if covered(side) else "s"
	var arm := p(skin,"M-33 0C-38 -45 34 -48 34 -4L30 29Q35 52 22 84L19 111Q17 130 -9 129Q-29 121 -25 98L-29 56Z",3.6)
	arm += p(skin+"1","M-31 1Q-14 37 24 18L21 40L29 34L18 83L11 104L-21 107L-25 69L-19 55Z")
	arm += p(skin+"2","M-26 41L-2 38L-19 57L-9 96L-23 83ZM27 43L9 76L18 47Z")
	arm += p(skin+"3","M-28 5Q-34 -27 -4 -30L20 -19L0 -15L-14 7ZM-9 41L7 32L12 49L-4 75Z")
	arm += p(skin+"4","M-28 -7Q-28 -30 -5 -31L-16 -23Z")
	if not bare():
		var half: bool = l.uniform == "training_shirt"
		arm = arm if half else ""
		arm += p("p","M-40 -4Q-36 -43 6 -42Q41 -40 41 1L39 37L45 52L39 64"+("Q9 74 -42 64L-44 34Z" if half else "L43 87L38 114L27 128L-28 126L-44 116L-41 98L-48 91L-44 31Z"),3.9)
		arm += p("p1","M-37 -7L-19 28L8 18L-11 39L35 23L14 47L35 46L33 63L-38 60Z")
		arm += p("p3","M-34 1Q-29 -39 8 -37L25 -26L-8 -25ZM-27 32L16 -4L9 14Z")
		arm += p("p4","M-28 -22L-11 -36L12 -36L-16 -30Z")
		if half:
			arm += p("none","M-39 57Q-3 65 38 57",5.0,"t")
		else:
			arm += p("p1","M-39 45L34 51L26 76L-19 85L36 84L32 119L-21 123L-40 114Z")
			arm += p("p2","M-36 52L38 50L2 58L27 63L-32 73L-5 62ZM-40 82L-3 97L30 88L-22 113Z")
			arm += p("a","M-34 -10L-18 -25L-25 15L-18 69L-25 94L-34 61Z")
			arm += p("none","M-33 -3L-27 47L-31 76",2.8,"t")
	if l.logo == "sleeve":
		arm += crest(-4,15,0.86)
	return arm


func lower(side: String) -> String:
	var material := "a" if covered(side) else "s"
	var s := p(material,"M-24 0Q-21 -24 2 -23Q25 -22 24 4Q32 34 19 70L16 105L-16 107L-24 58L-29 29Z",3.5)
	s += p(material+"1","M-18 -8L-15 25L0 78L14 60L13 96L-13 99L-27 27Z")
	s += p(material+"2","M-19 17L-7 57L-15 48L-22 18ZM11 6L19 -2L18 15Z")
	s += p(material+"3","M-10 8L4 -12L8 14L2 29L7 23L1 68Z")
	if not bare() and l.uniform != "training_shirt":
		s = p("p","M-38 -7L-26 -26L13 -28L34 -19L41 2L36 37L38 52L29 88L-29 93L-36 52L-43 42Z",3.9)
		s += p("p1","M-36 -3L0 -19L-21 12L33 1L-5 34L33 25L18 45L29 44L22 77L-24 84L-33 58Z")
		s += p("p2","M-35 9L25 -2L-24 24L-13 25L-37 35ZM-29 38L-10 49L29 34L-9 64L19 58L-14 74Z")
		s += p("p3","M-30 -4L-22 -21L5 -24L-15 -17ZM-17 28L32 8L26 22ZM26 55L33 45L30 61Z")
		s += p("a","M-31 77L32 74L23 101L-24 104Z",3.3)
		s += p("none","M-23 93L21 91",3.7,"t")
		if covered(side):
			# Over a long uniform the compression sleeve is worn externally
			# from the elbow down. Keep the difference visible under wraps.
			s += p("a","M-41 -2Q-5 5 39 -8L36 34L26 80L-25 85L-37 47Z",3.0)
			s += p("a1","M-35 3L-21 31L17 14L-10 46L25 45L12 78L-21 81Z")
			s += p("t","M-37 8L37 0L34 10L-35 20ZM-31 33L26 14L8 27Z")
	if l.wraps != "none" or l.gloves != "none":
		var start := 43 if l.wraps == "long" else 78
		var width := 30 if start == 43 else 24
		s += p("a","M-%d %dL%d %dL22 106L-21 108Z" % [width,start,width,start-2],3.2)
		for y in range(start+5,104,9):
			s += p("none","M-19 %dL19 %d" % [y,y-4 if y%2 else y+4],2.5,"a2")
		s += p("t","M-20 95L20 93L19 103L-20 105Z")
	return s


func hand() -> String:
	# Drawn upright, with the wrist meeting the base of the palm.
	var m := "s" if l.gloves == "none" else "a"
	var s := p(m,"M-17 16L-23 2L-21 -14L-13 -22L-2 -22L4 -25L16 -23L21 -12L25 2L19 11L12 20L-7 22Z",3.3)
	s += p(m+"1","M-20 -7L-9 3L17 -3L20 13L8 19L-13 18L-20 5Z")
	s += p(m+"3","M-19 -11L-13 -19L-3 -20L0 -14L4 -22L14 -20L16 -11L-3 -14Z")
	s += p("none","M-10 -17L-6 -8M2 -19L5 -8M13 -15L14 -7",1.9,m+"2")
	s += p(m,"M-20 4L-15 -6L-6 -7L4 1L15 4L11 10L1 11L-9 7L-13 12",2.4)
	s += p(m+"4","M-14 0L-9 -5L3 2L-10 1Z")
	if l.gloves == "padded":
		s += p("p","M-23 -9L-17 -23L9 -29L21 -23L26 -8L11 -3L-10 -6Z",3.7)
		s += p("t","M-21 -11L-16 -21L8 -25L0 -20L13 -20L3 -12Z")
	return s
