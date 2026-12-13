
callbacks.tick(0.1);callbacks.hud()
assert(callbacks.menu==nil,"Insert must remain exclusive to Vise")
assert(#renderedRects==0,"closed panel must not draw a list")
keys.CTRL,keys.ALT,keys.HOME=true,true,true;callbacks.tick(0.1);callbacks.hud()
assert(hasText("CAMERAS") and hasText("Camera 01") and hasText("Camera 02"),"real catalog camera rows not drawn")
assert(not hasText("UNAVAILABLE") and hasText("SELECT"),"availability probes must not block or label exact plans")
assert(renderedRects[1][1]==38,"panel must be viewport-anchored")
assert(textY("Hold camera")<textY("CAMERAS") and textY("Hold camera")<textY("Camera 01"),"hold switch must be above the shot list")
assert(hasText("OFF  Ctrl+Alt+PgUp"),"hold switch must display its OFF state")
keys.ENTER=true;callbacks.tick(0.1)
assert(storage.control.hold==true and storage.control.select==1 and storage.control.camera==0,"first camera selection not sent")
mem[node+0x30]=0
keys.DOWN=true;callbacks.tick(0.1)
keys.ENTER=true;callbacks.tick(0.1)
assert(storage.control.select==2 and storage.control.camera==1,"second camera selection not sent")
keys.PAGEDOWN=true;callbacks.tick(0.1)
assert(storage.control.next==1,"next hotkey failed")
keys.DOWN=true;callbacks.tick(0.1)
keys.ENTER=true;callbacks.tick(0.1)
assert(storage.control.select==3 and storage.control.camera==2,"previously unavailable camera must remain directly selectable")
-- A transient empty controller must not remove discovered camera rows.
put32(bridge,4);put32(bridge+16,0);put32(bridge+40,2)
callbacks.tick(0.1);clearDraws();callbacks.hud()
assert(hasText("Camera 01") and hasText("Camera 03"),"camera rows disappeared during an empty snapshot")
put32(bridge,6);put32(bridge+16,3);put32(bridge+40,3)
callbacks.tick(0.1)
keys.DOWN=true;callbacks.tick(0.1)
keys.UP=true;callbacks.tick(0.1)
keys.UP=true;callbacks.tick(0.1)
keys.UP=true;callbacks.tick(0.1)
keys.UP=true;callbacks.tick(0.1)
keys.ENTER=true;callbacks.tick(0.1)
assert(storage.control.hold==false,"hold control must be reachable above every plan")
keys.PAGEUP=true;callbacks.tick(0.1)
assert(storage.control.hold==true,"hold hotkey failed")
-- Scroll the long camera list to the bottom: Hold stays fixed in the header.
local fixedHoldY=textY("Hold camera")
for i=0,21 do
 local row=bridge+240+i*80
 for j=0,79 do mem[row+j]=0 end
 put32(row,i);put32(row+4,1)
 local label=string.format("Camera %02d",i+1)
 for j=1,#label do mem[row+8+j-1]=string.byte(label,j) end
end
put32(bridge,8);put32(bridge+16,22);put32(bridge+40,4)
callbacks.tick(0.1)
keys.UP=true;callbacks.tick(0.1);clearDraws();callbacks.hud()
assert(textY("Hold camera")==fixedHoldY,"hold switch scrolled out of its fixed position")
assert(not hasText("Camera 01"),"long list must actually scroll while Hold stays visible")
assert(hasText("ON  Ctrl+Alt+PgUp"),"hold switch must display its ON state")
keys.BACKSPACE=true;callbacks.tick(0.1);clearDraws();callbacks.hud()
assert(not hasText("CAMERAS"),"Backspace must close the panel")
assert(#renderedRects==0 and #renderedTexts==0,"closed menu must be completely hidden while holding")
assert(storage.control.hold==true,"closing the menu must preserve camera hold")
callbacks.unload("reload")
assert(storage.control.hold==true,"UI reload must not request release")
-- Controller steps follow the actual active ID, not an addon-local counter.
for i,id in {0,18,26} do
 local row=bridge+240+(i-1)*80
 put32(row,id);put32(row+4,if id==18 then 3 else 1)
end
put32(bridge,10);put32(bridge+16,3);put32(bridge+40,5)
callbacks.events["vi_cinematic.step"](1);callbacks.tick(0.1)
assert(storage.control.camera==26,"next must follow the actual non-contiguous active ID")
callbacks.events["vi_cinematic.step"](-1);callbacks.tick(0.1)
assert(storage.control.camera==0,"previous must use actual active state after another command")
for i=0,2 do put32(bridge+240+i*80+4,1) end
put32(bridge,12);put32(bridge+40,6)
callbacks.events["vi_cinematic.step"](-1);callbacks.tick(0.1)
assert(storage.control.camera==26,"previous with no active plan must wrap to the last catalog entry")
-- Idempotent hold/release events (used by the optional gamepad addon).
callbacks.events["vi_cinematic.release"]();callbacks.tick(0.1)
assert(storage.control.hold==false,"release event must drop the hold")
callbacks.events["vi_cinematic.hold"]();callbacks.tick(0.1)
assert(storage.control.hold==true,"hold event must turn the hold on")
local holdSeq=storage.control.seq
callbacks.events["vi_cinematic.hold"]();callbacks.tick(0.1)
assert(storage.control.hold==true and storage.control.seq==holdSeq,"hold event must never release or resend when already held")
keys.HOME=true;callbacks.tick(0.1)
mem[manager+0x3F6]=0;callbacks.tick(0.1)
assert(storage.control.hold==false,"must release on cinematic exit")
callbacks.unload();assert(storage.control.hold==false,"unload did not release")
print("PASS camera list UI: live catalog rows, stable rows, unrestricted direct select commands, viewport layout, controls, context exit")
