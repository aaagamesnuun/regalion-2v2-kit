extends Node2D
## 玉座戦の卓。どの席でも手元が自分。通信では席番号を回転させない。
const Game=preload("res://src/throne/game.gd")
const Bot=preload("res://src/throne/bot.gd")
const Card=preload("res://src/battle/card_actor.gd")
# 地と板と字は、画面の調子に合わせる（setup で tones()）。
var INK=Color("0a0d2b")
var PANEL=Color("161c42")
var BONE=Color("fff1cb")
var DIM=Color("a3aec9")
var HOT=Color("543324")
const GOLD=Color("f5b942")
const RED=Color("ff777a")
const SKY=Color("56d6ff")
const GREEN=Color("91ed85")
const DEFAULTS={"tempo":1.0,"live":false,"forward":false}
var opt=DEFAULTS.duplicate()
var game=Game.new()
var b
var me=0
var names=[]
var timer=0.0
var pause=0.0
var panel=""
var point=Vector2.ZERO
var selected=0
var cards={}
var buttons=[]
var anchors={}
var held=""
var consumed=false
var down_at=Vector2.ZERO
var peek
var veil
var overlay
var sent={}
var seq=[0,0,0,0,0]
var quiet=false
var reported=false
var notice=""
var notice_time=0.0
var report_box
var last_clock=-1
var floating=[]
var flash_id=""
var flash_seat=0
var flash_time=0.0

func tones():
	if b.look.plate_kind!="frame": return
	INK=b.look.INK2.lerp(b.look.INK,0.6)
	PANEL=b.look.INK
	BONE=b.look.BONE
	DIM=Color("a39d96")
	HOT=Color("4a1014")

func setup(parent,sd,replay):
	b=parent
	tones()
	quiet=replay
	var cfg=ConfigFile.new()
	if cfg.load("user://throne.cfg")==OK:
		for k in opt:
			var v=cfg.get_value("lab",k,opt[k])
			if typeof(v)==typeof(opt[k]): opt[k]=v
	opt.tempo=clampf(opt.tempo,0.5,3.0)
	me=b.c_me
	for i in 4:
		var label="あなた" if i==me and not b.spectator else ["白兎","青鷺","黒猫","赤狐"][i]
		if b.online and b.lob.seats[i]!="": label=b._nm(i,label)
		names.append("%d席 %s"%[i+1,label])
	game.setup(sd,Game.LIFE,opt.forward and not b.online)
	timer=b.game_limit
	busy_delay()
	z_index=10
	veil=Node2D.new()
	add_child(veil)
	veil.z_index=6
	veil.draw.connect(func(): veil.draw_rect(Rect2(0,150,1920,646),Color(INK,0.94)))
	overlay=Node2D.new()
	add_child(overlay)
	overlay.z_index=15
	overlay.draw.connect(draw_front)
	peek=Card.new()
	peek.setup(b,"","show",300)
	add_child(peek)
	peek.z_index=14
	peek.hide()
	report_box=TextEdit.new()
	report_box.position=Vector2(550,280)
	report_box.size=Vector2(820,480)
	report_box.add_theme_font_override("font",b.look.f_body)
	report_box.add_theme_font_size_override("font_size",24)
	report_box.z_index=16
	report_box.hide()
	add_child(report_box)
	if not quiet: resume()

func resume():
	quiet=false
	position=(b.sz-Vector2(1920,1080))*0.5
	sync()
	report()

func host_id():
	for id in b.lob.seats:
		if id!="" and b.lob.on.has(id): return id
	return ""

func robot(i):
	if not b.online: return i!=me or b.auto_me
	return b.lob.seats[i]=="" or not b.lob.on.has(b.lob.seats[i]) or (me==i and b.auto_me and not b.spectator)

func mine():
	return not b.spectator and game.players[me].hp>0 and (game.phase=="plan" or (game.phase in ["fight","block"] and me==game.actor()))

func submit(p,a):
	if not b.online:
		apply_move(p,a,false)
		return
	if sent.has(p): return
	var msg={"k":"throne","p":p,"seq":seq[p],"stage":game.phase,"r":game.rnd,"rev":game.rev,"a":a}
	if b.net.send(msg): sent[p]=Time.get_ticks_msec()

func receive(sender,d,replay):
	var p=int(d.get("p",-2))
	if p< -1 or p>3 or not d.get("a") is Array: return
	for field in ["stage","r","seq","rev"]:
		if not d.has(field): return
	if d.a.size()!=3 or typeof(d.a[1]) not in [TYPE_FLOAT,TYPE_INT] or typeof(d.a[2]) not in [TYPE_FLOAT,TYPE_INT]: return
	if sender==b.cid: sent.erase(p)
	if d.stage!=game.phase or int(d.r)!=game.rnd or int(d.seq)!=seq[p]: return
	if game.phase!="plan" and int(d.rev)!=game.rev: return
	var id="" if p<0 else b.lob.seats[p]
	if id=="" or not b.lob.on.has(id): id=host_id()
	if sender!=id: return
	apply_move(p,d.a,replay)

func busy_delay():
	pause={"plan":0.12,"fight":0.52,"block":0.65,"reveal":1.65,"over":0.0}[game.phase]

func apply_move(p,a,replay):
	var before=game.phase
	var round_before=game.rnd
	var flashed=""
	if a.size()==3 and a[0]=="play" and p>=0 and before!="plan" and int(a[1])>=0 and int(a[1])<game.players[p].hand.size():
		flashed=game.players[p].hand[int(a[1])]
	var hp_before={}
	if not replay and not b.instant:
		for t in anchors:
			hp_before[t]=game.players[-1-t].hp if t<0 else game.units[t].hp
	if not game.act(p,a): return
	if not hp_before.is_empty():
		for t in hp_before:
			var now=game.players[-1-t].hp if t<0 else game.units.get(t,{"hp":0}).hp
			var amount=maxi(0,now)-hp_before[t]
			if amount!=0:
				floating.append({"at":anchors[t],"delta":amount,"life":0.8})
	seq[p]+=1
	if round_before!=game.rnd: timer=b.game_limit
	if replay: return
	if p==me or before!=game.phase:
		selected=0
		held=""
		if panel=="exit" and game.phase=="over": panel=""
	busy_delay()
	if flashed!="":
		flash_id=flashed
		flash_seat=p
		flash_time=1.3
		pause=1.1
	if game.phase=="over": flash_time=0.0
	if before=="plan" and game.phase=="plan" and p!=me:
		if a[0] in ["ready","back"]: sync()
		return
	if before=="block" and a[0]=="block":
		flash_time=0.0
	if not b.instant:
		var sound={"attack":"pick","block":"hit","seat":"stamp","pass":"turn","play":"play","ready":"bell"}.get(a[0],"slide")
		b.sfx.play("draw" if game.phase=="reveal" else sound)
		if game.phase=="over": b.sfx.play("glory" if game.winner==me else "out")
	sync()
	report()

func report():
	if game.phase=="over" and not reported and (b.auto_run or b.auto_me):
		reported=true
		print("NET throne winner=",game.winner," round=",game.rnd," actions=",game.rev," hash=",JSON.stringify([game.players,game.units,game.reigns]).md5_text())
		print("AUTO ok=true")
		b.get_tree().quit()

func _process(delta):
	if quiet: return
	position=(b.sz-Vector2(1920,1080))*0.5
	if not b.online and panel!="": return
	if b.online and b.net_status!="open": queue_redraw(); return
	for p in sent.keys():
		if Time.get_ticks_msec()-sent[p]>4000: sent.erase(p)
	if floating:
		for f in floating: f.life-=delta*opt.tempo
		floating=floating.filter(func(f):return f.life>0)
		overlay.queue_redraw()
	if notice_time>0:
		notice_time-=delta
		if notice_time<=0: overlay.queue_redraw()
	if flash_time>0:
		flash_time-=delta*opt.tempo
		if flash_time<=0: sync()
	if game.phase=="over": return
	var leader=not b.online or b._is_host()
	if game.phase=="plan" and b.game_limit>0 and not b.instant:
		timer=maxf(0,timer-delta)
		if last_clock!=ceili(timer):
			last_clock=ceili(timer)
			queue_redraw()
		if timer<=0 and leader:
			submit(-1,["time",0,0])
			return
	pause-=delta*opt.tempo
	if pause>0 and not b.instant: return
	if game.phase=="reveal":
		if leader: submit(-1,["show",0,0])
		return
	var todo=game.living() if game.phase=="plan" else [game.actor()]
	for i in todo:
		if game.phase=="plan" and game.players[i].ready: continue
		if not robot(i) or sent.has(i): continue
		if b.online and not (i==me and b.auto_me and not b.spectator) and not leader: continue
		var a=Bot.move(game,i)
		submit(i,a)
		return
	if game.phase=="block" and mine() and not game.blockers() and not game.players[me].hand.any(func(id):return game.can_play(me,id)):
		submit(me,["block",0,0])

func actor(key,id,mode,w,pos,owner,highlight="",u={}):
	var a=cards.get(key)
	if a==null or a.cid!=id:
		if a!=null: a.queue_free()
		a=Card.new()
		a.setup(b,id,mode,w)
		a.card=Game.card(id)
		a.pid=owner
		a.mine=owner==me
		a.set_meta("team",int(owner!=me))
		a.position=pos+Vector2(0,32)
		add_child(a)
		cards[key]=a
		a.set_art_play(opt.live)
		a.redraw()
	a.set_meta("keep",true)
	a.set_meta("center",pos)
	a.set_w(w)
	a.z_index=8 if mode=="show" else 2
	if u:
		a.uid=u.uid
		a.set_pub({"atk":game.power(u),"hp":u.hp,"max_hp":a.card.hp,"kw":[],"sick":u.born==game.rnd,"tough":false,"crowned":u.uid==game.crown})
		a.set_tapped(u.tap)
	a.set_hl(highlight)
	a.go(pos,0.22 if u and u.tap else 0.0,1.0,0.16)
	return a

func sync():
	if quiet: return
	for a in cards.values(): a.set_meta("keep",false)
	anchors={}
	veil.visible=game.phase=="reveal"
	var targets=game.attacks(selected)
	var blocks=game.blockers()
	for j in 4:
		var p=(me+j+1)%4
		var cx=960 if p==me else 336+j*624
		anchors[-1-p]=Vector2(cx,762 if p==me else 111)
		var army=game.army(p).filter(func(u):return u.uid!=game.crown)
		for i in army.size():
			var pos=Vector2(cx+(i-(army.size()-1)*0.5)*(140 if p==me else 116),646 if p==me else 235)
			anchors[army[i].uid]=pos
	if game.crown: anchors[game.crown]=Vector2(960,438)
	for u in game.units.values():
		var hl=""
		if mine():
			if u.uid==selected: hl="select"
			elif u.uid in targets: hl="target"
			elif u.uid in blocks or game.attacks(u.uid) or game.can_seat(me,u.uid): hl="ready"
		if game.phase=="block" and u.uid in [game.pending.target,game.pending.src]: hl="target"
		actor("u"+str(u.uid),u.id,"unit",126 if u.uid==game.crown else (112 if u.p==me else 96),anchors[u.uid],u.p,hl,u)
	var s=game.players[me]
	if not b.spectator and s.hp>0:
		for i in s.hand.size():
			var pos=Vector2(960+(i-(s.hand.size()-1)*0.5)*minf(176,1380.0/maxi(1,s.hand.size()-1)),932)
			var ok=mine() and game.can_play(me,s.hand[i])
			actor("h"+str(i),s.hand[i],"hand",156,pos,me,"ready" if ok else "").set_dim(0 if ok else 0.23)
		if game.phase=="plan":
			for i in s.plan.size():
				actor("q"+str(i),s.plan[i],"hand",92,Vector2(88+i*minf(108,620.0/maxi(1,s.plan.size()-1)),468),me)
	if game.phase=="reveal":
		for p in game.shown:
			actor("r"+str(p),game.shown[p],"show",312,Vector2(360+400*p,515),p)
	elif flash_time>0:
		actor("flash",flash_id,"show",210,Vector2(1480,465),flash_seat)
	for k in cards.keys():
		if not cards[k].get_meta("keep"):
			cards[k].queue_free()
			cards.erase(k)
	update_peek()
	queue_redraw()
	overlay.queue_redraw()

func label(x,y,s,size=22,color=BONE,ci=self):
	b.look.tc(ci,b.look.f_body,Vector2(x,y),s,size,color)

func box(r,col= DIM,fill=PANEL,ci=self):
	b.look.stair(ci,r,3,2,fill)
	if b.look.plate_kind=="frame" and r.size.y>=56:
		b.look._iron(ci,r.grow(3),"R" if r.size.y>300 else "C",2.0 if r.size.y>300 else 1.0)
		if col!=DIM and r.size.y<300: b.look.stair_frame(ci,r.grow(6),3,2,col)
	else: b.look.stair_frame(ci,r,3,2,col)

func button(key,x,y,w,h,text,col=BONE,ci=self):
	var r=Rect2(x-w/2,y-h/2,w,h)
	buttons.append([key,r])
	var hot=r.has_point(point)
	if b.look.plate_kind=="frame":
		var res=b.look.btn_box(ci,r,"go" if key in ["end","seat"] else "",hot)
		label(res[0].get_center().x,res[0].get_center().y,text,24 if h>50 else 20,res[1] if hot or col!=SKY else SKY,ci)
		return
	box(r,col,col if hot else INK,ci)
	label(x,y,text,24 if h>50 else 20,INK if hot else col,ci)

func guide():
	if b.online and b.net_status!="open": return "再接続中…"
	if game.phase=="over": return "決着"
	if b.spectator or game.players[me].hp<=0: return "観戦中"
	match game.phase:
		"plan": return "全員の終了を待っています" if game.players[me].ready else "手札を押して予約。残したゴールドは戦闘で使えます"
		"reveal": return "全員の札を同時に公開"
		"block":
			var t=game.pending.target
			var dest="ライフ" if t<0 else Game.card(game.units[t].id).name
			if mine(): return dest+"を防御　駒でブロック ／ フラッシュ可"
			return "%d席が %s を防御中"%[game.actor()+1,dest]
		"fight":
			if not mine(): return "%s の攻撃　→　%d席"%[names[game.turn],game.prey(game.turn)+1]
			if selected:
				if game.attacks(selected): return "金枠を押して攻撃。右クリックで選択解除"
				if game.can_seat(me,selected): return "「交代する」か「即位する」を押す。状態は変わりません"
				return "召喚酔いで攻撃できません" if game.units[selected].born==game.rnd else "タップ中は攻撃できません"
			return "自分の駒を選ぶ　通常は%d席を攻撃 ／ 中央は誰でも狙える"%(game.prey(me)+1)
	return ""

func _draw():
	buttons=[]
	draw_rect(Rect2(-position,b.sz),INK)
	var stage={"plan":"アクション","fight":"コンバット","block":"ブロック","over":"決着","reveal":"一斉公開"}[game.phase]
	label(196,39,"R %02d   %s"%[game.rnd,stage],32,GOLD)
	label(894,39,guide(),24,GREEN if mine() else BONE)
	button("help",1494,39,148,44,"遊び方")
	button("lab",1640,39,116,44,"LAB",SKY)
	button("exit",1805,39,180,44,"卓を離れる")
	var s=game.players[me]
	for j in 4:
		var p=(me+j+1)%4
		var pl=game.players[p]
		var c=anchors[-1-p]
		var hot=(-1-p in game.attacks(selected) and mine()) or (game.phase=="block" and game.pending.target==-1-p)
		var col=GOLD if hot else (GREEN if game.phase in ["fight","block"] and game.actor()==p else (SKY if me==p else DIM))
		var r=Rect2(c-Vector2(299,30),Vector2(598,60))
		box(r,col,HOT if hot else PANEL)
		if pl.hp<=0:
			label(c.x,c.y,names[p]+"　脱落",24,DIM)
			continue
		label(c.x-184,c.y,names[p],20,col)
		label(c.x-32,c.y,"命 %d"%pl.hp,30,RED)
		var hidden=game.phase=="plan" and p!=me
		var mana=mini(10,game.rnd)+pl.bonus if hidden else pl.mana
		label(c.x+86,c.y,"魔 %d"%mana,26,SKY)
		var n=pl.hand.size()+(pl.plan.size() if hidden or game.phase=="reveal" else 0)
		var info="手%d 山%d"%[n,pl.deck.size()]
		if pl.ready and game.phase=="plan": info="準備完了"
		label(c.x+213,c.y,info,20,GREEN if pl.ready and game.phase=="plan" else BONE)
		if p!=me and game.phase=="fight" and p==game.prey(game.turn):
			draw_rect(Rect2(c.x-294,142,588,5),GOLD)
		if p!=me and not game.army(p): label(c.x,235,"──　空き　──",20,DIM)
	b.look.dash_line(self,Vector2(42,350),Vector2(1878,350),3,6,9,DIM)
	# 玉座の台座と三つの突起
	for j in 3:
		var w=216+j*30
		draw_rect(Rect2(960-w/2,521+j*7,w,5),GOLD)
	for x in [-1,1]:
		draw_polyline(PackedVector2Array([Vector2(960+x*88,514),Vector2(960+x*124,377),Vector2(960+x*90,404),Vector2(960+x*76,366)]),GOLD,5)
	if not game.crown:
		label(960,427,"空 位",32,GOLD)
		label(960,475,"駒を置く",19,BONE)
	else:
		label(960,330,"%d席の玉座"%(game.owner()+1),22,GOLD)
	if game.phase=="plan":
		if game.owner()>=0:
			label(1240,397,"%d席　＋1枚 / ＋1ゴールド"%(game.owner()+1),20,GOLD)
		label(390,381,"予約順　／　押すとその札以降を戻す",20,SKY)
		if not s.plan: label(390,452,"ここに手札を予約",26,DIM)
		if game.owner()==me and mine() and not s.ready: button("back",1248,467,262,60,"玉座から戻す",GOLD)
	else:
		label(385,392,"攻撃順",21,DIM)
		var seats=[]
		for i in game.order:
			if game.players[i].hp>0: seats.append(str(i+1)+"席")
		label(385,446," → ".join(seats),32,GOLD)
		if selected and game.can_seat(me,selected):
			button("seat",1240,454,240,66,"交代する" if game.crown else "即位する",GOLD)
		elif game.phase=="fight" and mine() and (not game.crown or game.owner()==me):
			label(395,503,"召喚した回も即位できます",21,GREEN)
	for i in mini(game.history.size(),5):
		label(1644,517-i*33,game.history[-1-i].left(22),20,BONE if i==0 else DIM)
	label(280,612,"玉座を守り切ると",22,GOLD)
	label(280,653,"終了時に 1枚　次の回に 1ゴールド",21,BONE)
	if s.bonus: label(280,697,"今回の追加ゴールド ＋1",23,SKY)
	elif game.phase=="fight" and mine() and game.owner()!=me:
		label(280,697,"通常の攻撃先　%d席"%(game.prey(me)+1),23,RED)
	label(122,1057,"ver%s  %s"%[b.Version.VERSION,b.Version.DATE],15,DIM)
	label(295,760,"ゴールド　%d / %d"%[s.mana,mini(10,game.rnd)+s.bonus],32,SKY)
	for i in mini(10,game.rnd)+s.bonus:
		var r=Rect2(146+i*28,790,21,12)
		draw_rect(r,SKY,i<s.mana,-1 if i<s.mana else 2)
	if game.phase=="plan" and b.game_limit>0:
		label(1638,596,"残り %d 秒"%ceili(timer),24,RED if timer<=15 else BONE)
		draw_rect(Rect2(1458,620,360*timer/b.game_limit,5),GOLD)
	if mine():
		var end={"plan":"終了を取り消す" if s.ready else "予約を確定","fight":"攻撃を終える","block":"ブロックしない"}[game.phase]
		button("end",1638,695,375,82,end,GREEN)
		label(1638,771,"Space　／　決定",18,DIM)
	elif game.phase!="over": label(1638,693,"相手の操作を待っています",22,DIM)
	for k in cards:
		var a=cards[k]
		var c=a.get_meta("center")
		if k.begins_with("h") and a.cid in Game.FLASH: label(c.x,1060,"フラッシュ",17,GOLD)
		if k.begins_with("u"):
			var u=game.units[a.uid]
			if (u.tap or u.born==game.rnd) and game.phase!="reveal":
				var y=c.y+87 if u.p!=me else c.y-96
				if a.uid==game.crown: label(802,c.y,"タップ" if u.tap else "酔い",19,GOLD)
				else: label(c.x,y,"タップ" if u.tap else "酔い",17,GOLD if u.tap else DIM)
	if panel!="": buttons=[]
	overlay.queue_redraw()

func draw_front():
	var ci=overlay
	if held.begins_with("u") and selected and point.distance_to(down_at)>42 and anchors.has(selected):
		var origin=anchors[selected]
		ci.draw_line(origin,point,INK,10)
		ci.draw_line(origin,point,GOLD,5)
		ci.draw_circle(point,12,GOLD,false,4)
	if game.phase=="block":
		var a=anchors[game.pending.src]
		var t=anchors[game.pending.target]
		var v=(t-a).normalized()
		t-=v*38
		ci.draw_line(a,t,INK,12)
		ci.draw_line(a,t,RED,6)
		ci.draw_colored_polygon(PackedVector2Array([t,t-32*v+v.orthogonal()*15,t-32*v-v.orthogonal()*15]),RED)
	if game.phase=="reveal":
		for p in 4:
			var x=360+400*p
			if p in game.shown:
				label(x,246,names[p],27,GOLD,ci)
			elif game.players[p].hp>0:
				label(x,246,names[p],27,DIM,ci)
				label(x,515,"──　見送り　──",22,DIM,ci)
	elif flash_time>0: label(1480,295,"%d席 フラッシュ"%(flash_seat+1),22,GOLD,ci)
	if game.phase!="reveal":
		for f in floating:
			var offset=Vector2(15,-16-70*(0.8-f.life))
			b.look.tc_bold(ci,b.look.f_head,f.at+offset,"%+d"%f.delta,39,RED if f.delta<0 else GREEN,8,INK)
	if notice_time>0:
		box(Rect2(510,542,900,48),BONE,INK,ci)
		label(960,566,notice,22,BONE,ci)
	if panel=="" and game.phase!="over": return
	buttons=[]
	ci.draw_rect(Rect2(-position,b.sz),Color(INK,0.87))
	box(Rect2(320,128,1280,824),GOLD,PANEL,ci)
	if panel=="help":
		label(960,202,"玉座戦　／　最後の一人が勝利",38,GOLD,ci)
		var lines=[
			"全員同じ30枚。ライフ10、場は玉座を含めて5体。山切れ後は引くたび1、2、3…点。",
			"毎回1枚引き、全駒を起こす。ゴールドは1から毎回1増えて全回復。基本上限は10。",
			"① 全員で手札を押して予約 → 確定。全員の終了か時間切れで1枚ずつ一斉公開。",
			"② 戦闘は前回の玉座の次席から。駒 → 金枠のライフかタップ中の駒を押して攻撃。",
			"通常は直前の生存席だけ。攻撃するとタップ。出た回は攻撃できないが守れる。",
			"③ 狙われた本人だけ、起きている別の駒を押してブロック。守った駒もタップ。",
			"駒同士は同時にダメージ。傷は残る。フラッシュは自分の戦闘・防御中も何枚でも。",
			"④ 自分の戦闘で駒を選び即位。玉座は起きていても全員の標的。全席を攻められる。",
			"王が起きていれば自分の戦闘中に交代。アクション中は戻せる。終了時に1枚、次回＋1ゴールド。"]
		for i in lines.size(): label(960,294+i*59,lines[i],23,SKY if i in [2,3,5,7] else BONE,ci)
	elif panel=="lab":
		button("bgm",1380,216,218,46,"BGM あり" if b.bgm_on else "BGM なし",BONE,ci)
		if b.juke.showing():
			var v=b.juke.vote_of(b.juke.cur().key)
			button("bgm_good",1324,270,104,46,"Good",GREEN if v>0 else BONE,ci)
			button("bgm_bad",1436,270,104,46,"Bad",GREEN if v<0 else BONE,ci)
		label(960,224,"LAB　玉座戦",38,GOLD,ci)
		button("tempo",960,342,780,66,"演出速度　×%.1f　（標準 1.0 ／ 0.5〜3.0）"%opt.tempo,SKY,ci)
		button("live",960,434,780,66,"札の絵　%s　（標準 静止）"%("動かす" if opt.live else "静止"),SKY,ci)
		button("forward",960,526,780,66,"次のひとり戦の攻撃先　%s席（標準 前）"%("次" if opt.forward else "前"),SKY,ci)
		button("reset",960,610,360,54,"初期値に戻す",BONE,ci)
		button("copy",755,731,370,66,"Agent用にコピー",GREEN,ci)
		button("save",1165,731,370,66,".txt保存",GREEN,ci)
	elif panel=="report":
		label(960,214,notice,24,GREEN,ci)
	elif panel=="exit":
		label(960,431,"この卓を離れますか？",36,BONE,ci)
		button("leave",960,590,400,76,"タイトルへ",RED,ci)
	else:
		var winner="引き分け" if game.winner<0 else names[game.winner]+" の勝利"
		label(960,290,winner,46,GOLD,ci)
		label(960,383,"全%dラウンド　／　攻撃%d回"%[game.rnd,game.hits],26,BONE,ci)
		for i in 4: label(960,470+i*56,"%s　　玉座を守った回数　%d"%[names[i],game.reigns[i]],26,SKY if i==me else BONE,ci)
		if not b.spectator:
			button("again",960,765,460,68,"もう一戦",GREEN,ci)
			if b.online: button("lobby",960,855,460,68,"待ち合わせへ",BONE,ci)
		button("leave",1370,855,290,68,"タイトルへ",BONE,ci)
		return
	button("close",960,873,320,60,"戻る",GREEN,ci)

func at_card():
	var keys=cards.keys()
	keys.reverse()
	for k in keys:
		var a=cards[k]
		if Rect2(a.get_meta("center")-a.size()/2,a.size()).has_point(point): return k
	return ""

func update_peek():
	var key=at_card()
	if (selected and key.begins_with("u")) or key=="" or panel!="" or game.phase in ["over","reveal"]:
		peek.hide()
		peek.set_art_sides(false)
		return
	var a=cards[key]
	if peek.cid!=a.cid or not peek.visible:
		peek.card=a.card
		peek.cid=a.cid
		peek.pub=a.pub
		peek.art.sync_to(a.art)
		peek.set_art_sides(true)
		peek.set_art_play(opt.live)
		peek.show()
		peek.redraw()
	peek.position=Vector2(234 if a.position.x>960 else 1690,397)
	peek.set_tilt(((point-a.get_meta("center"))/120.0).limit_length(1.0))

func tell(s):
	notice=s
	notice_time=2
	overlay.queue_redraw()

func input_event(ev):
	if quiet: return
	if ev is InputEventKey and ev.pressed and not ev.echo:
		if ev.keycode==KEY_ESCAPE: command("close")
		elif panel=="" and game.phase!="over":
			match ev.keycode:
				KEY_SPACE: command("end")
				KEY_B:
					b._key_bgm()
					tell("BGM あり" if b.bgm_on else "BGM なし")
				KEY_M:
					b._key(KEY_M)
					tell("消音" if b.muted else "音あり")
				KEY_H: command("help")
				KEY_L: command("lab")
		return
	if not (ev is InputEventMouseMotion or ev is InputEventMouseButton): return
	point=ev.position-position
	if ev is InputEventMouseMotion:
		update_peek()
		queue_redraw()
		return
	if ev.button_index==MOUSE_BUTTON_RIGHT and ev.pressed:
		command("close")
		return
	if ev.button_index!=MOUSE_BUTTON_LEFT: return
	if ev.pressed:
		consumed=false
		down_at=point
		held=at_card()
		for item in buttons:
			if item[1].has_point(point):
				held=""
				consumed=true
				command(item[0])
				return
		if panel!="" or game.phase=="over" or not mine(): return
		if selected and game.can_seat(me,selected) and Rect2(835,351,250,190).has_point(point):
			held=""
			consumed=true
			submit(me,["seat",selected,0])
			return
		if held.begins_with("u") and game.phase=="fight":
			var uid=int(held.substr(1))
			if game.units[uid].p==me:
				selected=uid
				sync()
	elif consumed: return
	elif held!="" and panel=="" and mine():
		var k=held
		held=""
		if not cards.has(k): return
		var x=int(k.substr(1))
		if k.begins_with("h"):
			if point.distance_to(down_at)>42 and point.y>810: return
			if game.can_play(me,cards[k].cid): submit(me,["play",x,0])
			else: tell("使用不可　ゴールド・場の空き・使用タイミングを確認")
		elif k.begins_with("q"): submit(me,["undo",x,0])
		elif k.begins_with("u"):
			if game.phase=="block" and x in game.blockers(): submit(me,["block",x,0])
			elif game.phase=="fight":
				if point.distance_to(down_at)>42 and game.can_seat(me,selected) and Rect2(830,353,260,192).has_point(point):
					submit(me,["seat",selected,0])
				else: try_attack()
		elif k=="flash": return
	elif not ev.pressed and mine() and panel=="" and selected and down_at.distance_to(point)<42:
		try_attack()

func try_attack():
	for t in game.attacks(selected):
		var size=Vector2(598,60) if t<0 else cards["u"+str(t)].size()+Vector2(10,10)
		if Rect2(anchors[t]-size/2,size).has_point(point):
			submit(me,["attack",selected,t])
			return

func command(k):
	match k:
		"bgm": b._key_bgm()
		"bgm_good": b.juke.vote(1)
		"bgm_bad": b.juke.vote(-1)
		"help","lab","exit": panel=k
		"close":
			report_box.hide()
			panel=""
			selected=0
			held=""
		"end":
			if mine(): submit(me,[{"plan":"ready","block":"block","fight":"pass"}[game.phase],0,0])
			return
		"back": submit(me,["back",0,0]); return
		"seat": submit(me,["seat",selected,0]); return
		"leave":
			if b.online: b._net_leave()
			b.phase="title"
			b.close_throne()
			b._redraw()
			return
		"again","lobby":
			if b.online: b.net.send({"k":"again","keep":k=="again","seed":randi_range(1,999999)})
			else: b.start_build("throne")
			return
		"live","forward","reset","tempo":
			if k=="reset": opt=DEFAULTS.duplicate()
			elif k=="tempo": opt.tempo=0.5 if opt.tempo>=3 else opt.tempo+0.5
			else: opt[k]=not opt[k]
			var cfg=ConfigFile.new()
			for key in opt:
				if opt[key]!=DEFAULTS[key]: cfg.set_value("lab",key,opt[key])
			cfg.save("user://throne.cfg")
			for a in cards.values(): a.set_art_play(opt.live)
		"save","copy":
			var text="レガリオン 玉座戦 ver%s\n"%b.Version.VERSION
			for key in opt:
				text+="%s　%s　標準 %s %s\n"%[{"live":"絵を動かす","forward":"ひとり戦で次席を攻撃","tempo":"演出速度"}[key],opt[key],DEFAULTS[key],"変更" if opt[key]!=DEFAULTS[key] else ""]
			text+="要望\n"
			report_box.text=text
			report_box.show()
			report_box.select_all()
			panel="report"
			if k=="copy":
				DisplayServer.clipboard_set(text)
				notice="コピーしました。必要なら下の全文を選択できます"
			elif b._is_web():
				JavaScriptBridge.download_buffer(text.to_utf8_buffer(),"regalion-lab.txt","text/plain")
				notice="regalion-lab.txt"
			else:
				var path=OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)+"/regalion-lab-%d.txt"%Time.get_ticks_msec()
				var f=FileAccess.open(path,FileAccess.WRITE)
				notice="保存できません。下の全文をコピーしてください"
				if f:
					f.store_string(text)
					notice="ダウンロードに保存　"+path.get_file()
	sync()
