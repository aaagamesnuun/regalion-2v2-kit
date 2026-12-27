extends RefCounted
## 玉座戦。席・駒番号は全端末で共通。負の対象はライフ（-1〜-4）。
const Ink = preload("res://src/tag/cards.gd")
const POOL = {
	"a07":[3,4,1,"牙","ブロックされた時の余剰ダメージは相手のライフへ。"],
	"a06":[2,2,1,"空襲","ライフを攻撃すると、ブロックされても追加で1点。"],
	"a13":[5,5,4,"虹","ライフを攻撃すると、ブロックされても追加で2点。"],
	"c11":[2,2,2,"王冠","玉座から攻撃時、攻撃力＋3。"],
	"c10":[4,3,3,"花火","登場時、他の全員のライフに1点。"],
	"c17":[3,3,3,"満月","敵の玉座を攻撃時、攻撃力＋3。"],
	"b08":[3,4,3,"泥","自分の手番終了時に体力を1失う。"],
	"b03":[2,2,2,"七転","フラッシュ。すぐに守れる。"],
	"b11":[4,4,4,"茸","ブロックされた時、攻撃力＋3。"],
	"c04":[2,3,1,"泡","倒れた時、他の全員のライフに1点。"],
	"a01":[1,2,1,"走り屋","玉座へ攻撃時、攻撃力＋2。"],
	"a02":[1,1,1,"毒針","戦った相手も倒す。"],
	"b02":[1,1,2,"救護","登場時、ライフを2回復。"],
	"a03":[1,1,2,"灯火","倒れた時、1枚引く。"],
	"b01":[1,1,1,"伏兵","フラッシュ。すぐに守れる。"],
	"a05":[2,2,2,"拳","ブロック時、攻撃力＋2。"],
	"b04":[2,1,4,"鐘","玉座にいる間、攻撃力＋2。"],
	"a04":[2,3,1,"狩人","タップ中の駒を攻撃時、反撃を受けない。"],
	"b05":[2,1,2,"妖精","フラッシュ。登場時、ライフを1回復。"],
	"a16":[1,0,0,"風","フラッシュ。自分の駒すべてを起こす。召喚酔いは残る。"],
	"b15":[2,0,0,"胞子","フラッシュ。自分の全駒の体力＋2。"],
	"a08":[3,3,2,"群れ","登場時、狼 1/1 を1体出す。"],
	"a09":[3,4,2,"影","玉座の駒を攻撃時、反撃を受けない。"],
	"b07":[3,2,3,"縫い目","フラッシュ。すぐに守れる。"],
	"b09":[3,2,2,"知恵","登場時、1枚引く。"],
	"a10":[4,5,3,"突進","ブロックされた時の余剰ダメージは相手のライフへ。"],
	"b10":[4,3,6,"輪","玉座にいる間、受けるダメージを1減らす。"],
	"a12":[5,4,4,"狐火","登場時、自分以外の全員のライフに2点。"],
	"b12":[5,3,7,"砦","登場時、ライフを3回復。"],
	"a14":[7,7,6,"蝕冠","登場時、敵の玉座の駒に5点。"],
}
const FLASH = ["b03","b01","b05","b07","a16","b15"]
const CAP = 5
const LIFE = 10
var players := []
var units := {}
var crown := 0
var serial := 0
var rnd := 0
var phase := ""
var first := 0
var turn := 0
var order := []
var pending := {}
var winner := -2
var history := []
var shown := {}
var rev := 0
var max_life := LIFE
var forward := false
var reigns := [0,0,0,0]
var hits := 0
var fatigue_deaths := 0

static func card(id):
	var c = Ink.get_card(id).duplicate(true)
	var v = POOL.get(id,[1,1,1,"","群れが呼んだ狼。"])
	c.cost = v[0]
	c.atk = v[1]
	c.hp = v[2]
	c.kw = []
	c.text = v[4]
	return c

func setup(sd:int, life:=LIFE, reverse:=false):
	max_life = life
	forward = reverse
	var rng = RandomNumberGenerator.new()
	rng.seed = sd
	first = rng.randi_range(0,3)
	for i in 4:
		var deck = POOL.keys()
		for j in range(deck.size()-1,0,-1):
			var k = rng.randi_range(0,j)
			var x = deck[j]
			deck[j] = deck[k]
			deck[k] = x
		# 初手に1マナの駒を1枚保証
		for id in deck:
			if POOL[id][0]==1 and POOL[id][1]>0:
				deck.erase(id)
				deck.push_front(id)
				break
		players.append({"hp":life,"mana":0,"deck":deck,"hand":[],"plan":[],"ready":false,"fatigue":0,"bonus":0})
		draw(i,4)
	begin()

func log_line(s):
	history.append(s)
	if history.size()>16: history.pop_front()

func owner():
	return units[crown].p if crown else -1

func army(p):
	var a = []
	for u in units.values():
		if u.p==p: a.append(u)
	return a

func living():
	var a = []
	for i in 4:
		if players[i].hp>0: a.append(i)
	return a

func neighbor(p,step):
	for n in range(1,4):
		var i = posmod(p+n*step,4)
		if players[i].hp>0: return i
	return -1

func prey(p):
	return neighbor(p,1 if forward else -1)

func draw(p,n=1):
	var s = players[p]
	for j in n:
		if s.deck.is_empty():
			s.fatigue+=1
			if s.hp>0 and s.hp<=s.fatigue: fatigue_deaths+=1
			s.hp-=s.fatigue
			log_line("%d席 山切れ −%d"%[p+1,s.fatigue])
		else:
			var id = s.deck.pop_front()
			if s.hand.size()<10: s.hand.append(id)
			else: log_line("%d席 手札が満杯"%[p+1])

func clean():
	for u in units.values():
		if u.hp<=0:
			units.erase(u.uid)
			if u.id=="c04":
				for i in 4:
					if i!=u.p: players[i].hp-=1
			if u.id=="a03" and players[u.p].hp>0: draw(u.p)
	for u in units.values():
		if players[u.p].hp<=0: units.erase(u.uid)
	if not units.has(crown): crown=0
	var alive = living()
	if alive.size()<=1:
		phase="over"
		winner=alive[0] if alive else -1
		return true
	return false

func begin():
	rnd+=1
	phase="plan"
	shown.clear()
	for u in units.values(): u.tap=false
	if owner()>=0: first=neighbor(owner(),1)
	elif rnd>1: first=neighbor(first,1)
	for p in living():
		var s=players[p]
		s.ready=false
		s.bonus=int(owner()==p)
		s.mana=mini(rnd,10)+s.bonus
		draw(p)
	if clean(): return
	order=[]
	for j in 4:
		var i=(first+j)%4
		if players[i].hp>0: order.append(i)
	turn=order[0]
	log_line("第%d回　%d席から戦闘"%[rnd,turn+1])

func advance():
	while order and players[order[0]].hp<=0: order.pop_front()
	if order:
		turn=order[0]
		phase="fight"
		return
	if crown:
		var p=owner()
		reigns[p]+=1
		log_line("%d席 玉座で1枚引く"%[p+1])
		draw(p)
	if not clean(): begin()

func spawn(p,id):
	if army(p).size()>=CAP: return
	serial+=1
	var c=POOL.get(id,[1,1,1])
	units[serial]={"uid":serial,"id":id,"p":p,"atk":c[1],"hp":c[2],"born":rnd,"tap":false}

func play(p,id):
	var s=players[p]
	if POOL[id][1]>0: spawn(p,id)
	match id:
		"b02","b05","b12": s.hp=mini(max_life,s.hp+{"b02":2,"b05":1,"b12":3}[id])
		"b09": draw(p)
		"a08": spawn(p,"a08t")
		"a16":
			for u in army(p): u.tap=false
		"b15":
			for u in army(p): u.hp+=2
		"a12","c10":
			for i in living():
				if i!=p: players[i].hp-=2 if id=="a12" else 1
		"a14":
			if crown and owner()!=p: harm(units[crown],5)

func reveal():
	shown={}
	for p in living():
		if players[p].plan: shown[p]=players[p].plan.pop_front()
	if shown.is_empty():
		advance()
		return
	# 同じ列の登場と効果が全員済んでから脱落判定
	for p in shown: play(p,shown[p])
	clean()

func actor():
	return pending.def if phase=="block" else turn

func can_play(p,id):
	var s=players[p]
	if s.hp<=0 or id not in s.hand or s.mana<POOL[id][0]: return false
	if phase=="plan":
		if s.ready: return false
	elif phase not in ["fight","block"] or p!=actor() or id not in FLASH: return false
	var count=army(p).size()
	for x in s.plan:
		if POOL[x][1]>0: count+=2 if x=="a08" else 1
	if POOL[id][1]>0: return count<CAP
	return count>0

func power(u):
	return u.atk+(2 if u.id=="b04" and u.uid==crown else 0)

func harm(u,n):
	u.hp-=maxi(0,n-int(u.id=="b10" and u.uid==crown))

func attacks(uid):
	var a=[]
	if phase!="fight" or not units.has(uid): return a
	var u=units[uid]
	if u.p!=turn or u.born==rnd or u.tap: return a
	for p in living():
		if p==turn: continue
		if uid==crown or p==prey(turn): a.append(-1-p)
		for v in army(p):
			if v.uid==crown or (v.tap and (uid==crown or p==prey(turn))): a.append(v.uid)
	return a

func blockers():
	var a=[]
	if phase=="block":
		for v in army(pending.def):
			if not v.tap and v.uid!=pending.target: a.append(v.uid)
	return a

func can_seat(p,uid):
	return phase=="fight" and p==turn and units.has(uid) and units[uid].p==p and uid!=crown and (not crown or (owner()==p and not units[crown].tap))

func resolve(b):
	var u=units[pending.src]
	var t=b if b else pending.target
	var p=pending.def
	var n=power(u)+ (2 if t==crown and u.id=="a01" else 0)
	if t==crown and u.id=="c17": n+=3
	if u.uid==crown and u.id=="c11": n+=3
	if b and u.id=="b11": n+=3
	if pending.target<0 and u.id in ["a06","a13"]: players[p].hp-=1 if u.id=="a06" else 2
	if t<0:
		players[p].hp-=n
		log_line("%d席 → %d席　−%d"%[turn+1,p+1,n])
	else:
		var v=units[t]
		var safe=(u.id=="a04" and v.tap) or (u.id=="a09" and t==crown)
		if b: v.tap=true
		harm(v,n)
		if b and u.id in ["a10","a07"]: players[p].hp+=mini(0,v.hp)
		if not safe: harm(u,power(v)+(2 if b and v.id=="a05" else 0))
		if v.id=="a02" and not safe: u.hp=0
		if u.id=="a02": v.hp=0
		log_line("%d席 %s　%s / %s"%[p+1,"防御" if b else "応戦","攻撃側×" if u.hp<=0 else "攻撃側○","守備側×" if v.hp<=0 else "守備側○"])
	pending={}
	phase="fight"
	if not clean(): advance()

# 指示は [動作, 引数, 対象]。待ち時間と公開の進行だけが親の操作。
func act(p:int,a:Array):
	if a.size()!=3 or phase=="over": return false
	var k=str(a[0])
	var x=int(a[1])
	var y=int(a[2])
	if p==-1:
		if k=="show" and phase=="reveal": reveal()
		elif k=="time" and phase=="plan":
			phase="reveal"
			reveal()
		else: return false
	elif p<0 or p>3 or players[p].hp<=0: return false
	else:
		var s=players[p]
		if k=="play":
			if x<0 or x>=s.hand.size(): return false
			var id=s.hand[x]
			if not can_play(p,id): return false
			s.hand.remove_at(x)
			s.mana-=POOL[id][0]
			if phase=="plan": s.plan.append(id)
			else:
				play(p,id)
				log_line("%d席 フラッシュ %s"%[p+1,card(id).name])
		elif phase=="plan":
			if k=="ready":
				s.ready=not s.ready
				if living().all(func(i):return players[i].ready):
					phase="reveal"
					reveal()
			elif s.ready: return false
			elif k=="undo" and x>=0 and x<s.plan.size():
				# 狼の追加枠などが変わるため、以降も一緒に戻す
				while s.plan.size()>x:
					var id=s.plan.pop_back()
					s.mana+=POOL[id][0]
					s.hand.append(id)
			elif k=="back" and owner()==p: crown=0
			else: return false
		elif phase=="fight" and turn==p:
			if k=="seat" and can_seat(p,x):
				crown=x
				log_line("%d席 即位 %s"%[p+1,card(units[x].id).name])
			elif k=="attack" and y in attacks(x):
				units[x].tap=true
				hits+=1
				phase="block"
				pending={"src":x,"target":y,"def":-1-y if y<0 else units[y].p}
			elif k=="pass":
				for u in army(p):
					if u.id=="b08": u.hp-=1
				order.pop_front()
				if not clean(): advance()
			else: return false
		elif phase=="block" and p==actor() and k=="block" and (x==0 or x in blockers()): resolve(x)
		else: return false
	rev+=1
	return true
