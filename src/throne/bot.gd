extends RefCounted

static func move(g,p):
	var s=g.players[p]
	var best=-1
	var score=-1
	var mine=g.army(p)
	if g.phase=="plan":
		if g.owner()==p and g.units[g.crown].hp<2: return ["back",0,0]
		for i in s.hand.size():
			var id=s.hand[i]
			if not g.can_play(p,id): continue
			var v=g.POOL[id]
			if id in g.FLASH and (id!="b15" or mine.size()<3): continue
			var rank=v[1]+v[2]+int(id=="a08")*2+int(id=="a12")*4
			if rank>score:
				best=i
				score=rank
		return ["play",best,0] if best>=0 else ["ready",0,0]
	if g.phase=="block":
		var src=g.units[g.pending.src]
		var danger=g.power(src)
		var target=g.pending.target
		for uid in g.blockers():
			var u=g.units[uid]
			var rank=5*int(u.hp>danger)+4*int(g.power(u)>=src.hp or u.id=="a02")-u.atk-3*int(uid==g.crown)
			if rank>score or best<0:
				best=uid
				score=rank
		if best<0 or score<1:
			for i in s.hand.size():
				var id=s.hand[i]
				if not g.can_play(p,id): continue
				if id=="a16" and not mine.any(func(u):return u.tap and u.uid!=target): continue
				if id=="b15" and best<0 and target<0: continue
				return ["play",i,0]
		if target<0 and s.hp>danger+4 and score<0 and danger<3: best=-1
		if target>0 and target!=g.crown and score<1: best=-1
		return ["block",maxi(0,best),0]
	for u in mine:
		if not g.can_seat(p,u.uid): continue
		var rank=u.hp*2+u.atk+int(u.id=="b04")*3
		if g.crown and rank<=g.units[g.crown].hp*2+g.units[g.crown].atk+int(g.units[g.crown].id=="b04")*3: continue
		if rank>score:
			score=rank
			best=u.uid
	if best>=0: return ["seat",best,0]
	var pick=[]
	for u in mine:
		for t in g.attacks(u.uid):
			var rank=g.power(u)
			if t<0:
				var hp=g.players[-1-t].hp
				rank+=100 if hp<=rank else 4+int(hp<6)*3
			else:
				var v=g.units[t]
				if t==g.crown: rank+=7
				if v.hp<=rank or u.id=="a02": rank+=v.atk+3
				elif t!=g.crown: continue
				if g.power(v)>=u.hp: rank-=u.atk
			if rank>score:
				pick=["attack",u.uid,t]
				score=rank
	if pick: return pick
	if "a16" in s.hand and g.can_play(p,"a16") and mine.any(func(u):return u.tap and u.born<g.rnd):
		return ["play",s.hand.find("a16"),0]
	return ["pass",0,0]
