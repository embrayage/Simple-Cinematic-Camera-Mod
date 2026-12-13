assert(tick,"missing addon tick")
local function countRelease() local n=0;for _,e in emitted do if e.name=="vi_cinematic.release" then n+=1 end end return n end
held.R3=true;advance(0.1);held.R3=false;advance(0.1)
assert(countRelease()==1,"a short R3 tap must release the hold")
held.R3=true;advance(0.1);advance(0.6);held.R3=false;advance(0.1)
assert(countRelease()==1,"holding R3 (look behind) must not release")
held.LB=true;held.R3=true;advance(0.1);held.R3=false;advance(0.1)
assert(countRelease()==1,"R3 used together with the modifier must not release")
held.LB=false;held.R3=true;advance(0.1);held.LB=true;advance(0.1);held.R3=false;advance(0.1);held.LB=false
assert(countRelease()==1,"R3 released while the modifier is held must not release")
held.R3=true;advance(0.1);held.R3=false;advance(0.1)
assert(countRelease()==2,"a later short tap must release again")
print("PASS optional gamepad release: short R3 tap only")
