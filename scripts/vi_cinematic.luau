-- TITLE_BASE, SESSION, UI_STATE and BRIDGE_TOKEN are supplied by the backend.
-- Vise UI only reads snapshots and sends session-bound commands.
local base=tonumber(string.sub(TITLE_BASE,3),16)
local bridge=tonumber(string.sub(UI_STATE,3),16)
local previousEpoch=vise.storage.get("epoch")
local epoch=if type(previousEpoch)=="number" then math.floor(previousEpoch)+1 else 1
vise.storage.set("epoch",epoch)
local seq,nextNumber,selectNumber,scanNumber=0,0,0,0
local savedControl=vise.storage.get("control")
local requested=type(savedControl)=="table" and savedControl.session==SESSION and savedControl.hold==true
local choice=-1
local choiceController="0x0"
local online,cinematic,held=false,false,false
local pendingToggle,pendingNext,pendingRelease,pendingMenu=false,false,false,false
local pendingHold=false
local pendingCamera=nil
local pendingStep=0
local panelVisible,selectedRow,scroll=false,1,1
local elapsed,lastBeatAt,lastHeartbeat=0,0,-1
local lastCatalogRevision=-1
local lastCinematic=false
local catalog={rows={},available=false,cinematic=false,root=0,message="Discovering cameras",state=0,checking=false}
local send

local function read(address,size)
    if type(address)~="number" or address<0x10000 or address>=0x800000000000 then return nil end
    return vise.memory.read(address,size)
end
local function number64(raw,offset)
    return buffer.readu32(raw,offset)+buffer.readu32(raw,offset+4)*4294967296
end
local function pointer(address)
    local raw=read(address,8)
    return if raw then number64(raw,0) else 0
end
local function u32(address)
    local raw=read(address,4)
    return if raw then buffer.readu32(raw,0) else nil
end
local function text(raw,offset,size)
    return string.match(buffer.readstring(raw,offset,size),"^[^%z]*") or ""
end
send=function()
    seq+=1
    local ok=vise.storage.set("control",{session=SESSION,epoch=epoch,seq=seq,hold=requested,next=nextNumber,
        select=selectNumber,camera=choice,controller=choiceController,scan=scanNumber})
    if not ok then requested=false end
end
send()

local function sampleCatalog()
    local header=read(bridge,240)
    if not header or buffer.readu32(header,4)~=0x56494332 or buffer.readu32(header,8)~=2
        or buffer.readu32(header,232)~=BRIDGE_TOKEN then catalog.available=false;return end
    local revision=buffer.readu32(header,0)
    if revision%2~=0 then return end
    local heartbeat=buffer.readu32(header,40)
    if heartbeat~=lastHeartbeat then lastHeartbeat=heartbeat;lastBeatAt=elapsed end
    if elapsed-lastBeatAt>2 then catalog.available=false;return end
    local count=buffer.readu32(header,16)
    if count>64 then catalog.available=false;return end
    if revision==lastCatalogRevision then return end
    local rows={}
    for i=0,count-1 do
        local raw=read(bridge+240+i*80,80)
        if not raw then return end
        local flags=buffer.readu32(raw,4)
        rows[i+1]={index=buffer.readi32(raw,0),label=text(raw,8,48),
            supported=bit32.band(flags,1)~=0,active=bit32.band(flags,2)~=0,
            prepared=bit32.band(flags,4)~=0,available=bit32.band(flags,8)~=0,
            unavailable=bit32.band(flags,16)~=0}
    end
    if u32(bridge)~=revision then return end
    local flags=buffer.readu32(header,12)
    -- Preserve discovered rows across transient empty controller snapshots.
    if #rows==0 and #catalog.rows>0 then rows=catalog.rows end
    lastCatalogRevision=revision
    catalog={rows=rows,available=bit32.band(flags,1)~=0,cinematic=bit32.band(flags,2)~=0,
        checking=bit32.band(flags,4)~=0,root=number64(header,32),
        message=text(header,48,184),state=buffer.readu32(header,24)}
end

local function sample()
    online,cinematic,held=false,false,false
    local manager=pointer(base+0x98C1478)
    local flag=read(manager+0x3F6,1)
    if not flag then return end
    cinematic=bit32.band(buffer.readu8(flag,0),1)~=0
    local root=pointer(pointer(manager+0x298)+0x18)
    if pointer(root)~=base+0x65B03D0 then return end
    online=true
    local node=pointer(root+0xE8)
    if node==0 then
        local flags=read(root+0xF0,1)
        if flags and bit32.band(buffer.readu8(flags,0),1)~=0 then node=pointer(root+0xE0) else
            local index,count=u32(root+0xD0),u32(root+0x44)
            if index and count and index<count and count<=64 then node=pointer(pointer(root+0x48)+index*8) end
        end
    end
    local nodeType=pointer(node)-base
    local timer=read(node+0x30,1)
    held=cinematic and (nodeType==0x65B08E0 or nodeType==0x65B0CC0)
        and pointer(node+0x18)==pointer(manager+0x230) and timer~=nil and buffer.readu8(timer,0)==0
end

local function rows()
    local result={{kind="hold",label="Hold camera",badge=(if requested then "ON" else "OFF").."  Ctrl+Alt+PgUp",enabled=online and cinematic}}
    for _,camera in catalog.rows do
        local badge=if camera.active then "ACTIVE" else "SELECT"
        table.insert(result,{kind="camera",index=camera.index,label=camera.label,badge=badge,
            enabled=catalog.available})
    end
    table.insert(result,{kind="next",label="Next shot",badge="Ctrl+Alt+PgDn",enabled=cinematic and requested})
    table.insert(result,{kind="auto",label="Return to automatic",badge="",enabled=requested})
    table.insert(result,{kind="close",label="Close menu",badge="Backspace",enabled=true})
    return result
end
local function move(direction)
    local items=rows()
    for _=1,#items do
        selectedRow=((selectedRow-1+direction)%#items)+1
        if items[selectedRow].enabled then return end
    end
end
local function setPanel(value)
    panelVisible=value
    if value then
        scanNumber+=1;send()
        selectedRow=if #catalog.rows>0 then 2 else 1
        scroll=2
        local items=rows()
        if not items[selectedRow].enabled then move(1) end
    end
    vise.log("[VI-Cam-Manual] camera panel "..(if value then "opened" else "closed"))
end
local function apply(row)
    if not row or not row.enabled then return end
    if row.kind=="camera" then
        requested=true;choice=row.index
        choiceController=string.lower(string.format("0x%X",catalog.root))
        selectNumber+=1;send()
    elseif row.kind=="hold" then pendingToggle=true
    elseif row.kind=="next" then pendingNext=true
    elseif row.kind=="auto" then pendingRelease=true
    elseif row.kind=="close" then setPanel(false) end
end

vise.on_tick(function(dt)
    elapsed+=if type(dt)=="number" and dt>0 and dt<1 then dt else 0
    local toggle=vise.input.just_pressed("PAGEUP")
    local nextKey=vise.input.just_pressed("PAGEDOWN")
    local home=vise.input.just_pressed("HOME")
    local up=vise.input.just_pressed("UP")
    local down=vise.input.just_pressed("DOWN")
    local enter=vise.input.just_pressed("ENTER")
    local back=vise.input.just_pressed("BACKSPACE")
    local chord=vise.input.is_down("CTRL") and vise.input.is_down("ALT")
    sample();sampleCatalog()
    if pendingStep~=0 then
        if pendingCamera==nil and online and cinematic and catalog.available and #catalog.rows>0 then
            local active=0
            for i,camera in catalog.rows do if camera.active then active=i;break end end
            local target=if active==0 then (if pendingStep>0 then 1 else #catalog.rows)
                else ((active-1+pendingStep)%#catalog.rows)+1
            pendingCamera=catalog.rows[target].index
        end
        pendingStep=0
    end
    if pendingCamera~=nil then
        for _,row in rows() do
            if row.kind=="camera" and row.index==pendingCamera then apply(row);break end
        end
        pendingCamera=nil
    end
    local items=rows()
    selectedRow=math.clamp(selectedRow,1,#items)
    if pendingMenu or (chord and home) then pendingMenu=false;setPanel(not panelVisible)
    elseif panelVisible then
        if back then setPanel(false)
        elseif up then move(-1)
        elseif down then move(1)
        elseif enter then apply(rows()[selectedRow]) end
    end
    if lastCinematic and not cinematic and requested then pendingRelease=true end
    lastCinematic=cinematic
    if pendingHold then
        pendingHold=false
        if online and cinematic and not requested then requested=true;send() end
    end
    if pendingRelease then
        pendingRelease,pendingToggle,pendingNext=false,false,false;requested=false;send()
    elseif pendingToggle or (chord and toggle) then
        pendingToggle=false
        if online and cinematic then requested=not requested;send() end
    end
    if pendingNext or (chord and nextKey) then
        pendingNext=false
        if requested and cinematic then nextNumber+=1;send() end
    end
end)
vise.events.on("vise.mods.restore_all",function() pendingRelease=true end)
vise.events.on("vi_cinematic.toggle",function() pendingToggle=true end)
vise.events.on("vi_cinematic.next",function() pendingNext=true end)
vise.events.on("vi_cinematic.release",function() pendingRelease=true end)
vise.events.on("vi_cinematic.hold",function() pendingHold=true end)
vise.events.on("vi_cinematic.menu",function() pendingMenu=true end)
vise.events.on("vi_cinematic.select",function(index)
    if type(index)=="number" and index==math.floor(index) and index>=0 and index<64 then pendingCamera=index end
end)
vise.events.on("vi_cinematic.step",function(direction)
    if direction==1 or direction==-1 then pendingStep=direction end
end)
vise.on_unload(function(reason)
    if reason~="reload" then requested=false;send() end
end)

local function drawPanel()
    local width,height=vise.ui.viewport_size()
    if width<=0 or height<=0 then return end
    local items=rows()
    local x,y=32,math.max(24,math.floor(height*0.06))
    local w=math.min(620,width-64)
    local maxHeight=math.min(680,height-y-24)
    local visible=math.min(#items-1,math.max(1,math.floor((maxHeight-218)/36)))
    if w<340 or maxHeight<250 then return end
    if selectedRow>1 then
        if selectedRow<scroll then scroll=selectedRow end
        if selectedRow>=scroll+visible then scroll=selectedRow-visible+1 end
    end
    scroll=math.clamp(scroll,2,math.max(2,#items-visible+1))
    local h=154+visible*36+64
    vise.ui.draw_rect(x+6,y+7,w,h,0,0,0,0.30,10)
    vise.ui.draw_rect(x,y,w,h,0.035,0.055,0.085,0.97,10)
    vise.ui.draw_rect(x,y,5,h,0.18,0.78,0.92,1,3)
    vise.ui.draw_text(x+22,y+18,"Simple Cinematic Camera Mod",0.93,0.97,1,1)
    vise.ui.draw_text(x+w-135,y+18,if held then "MANUAL HOLD" else "EXPERIMENTAL",0.45,0.78,0.84,1)
    vise.ui.draw_line(x+22,y+48,x+w-22,y+48,0.17,0.29,0.36,1,1)
    vise.ui.draw_text(x+22,y+104,"CAMERAS",0.40,0.78,0.87,1)
    local message=if not cinematic then "Enter the game's cinematic mode in a vehicle"
        elseif not catalog.available then "Camera selector unavailable"
        elseif catalog.checking then "Checking camera availability..."
        elseif #catalog.rows==0 then "No camera entries in this context" else catalog.message
    vise.ui.draw_text(x+22,y+130,message,0.85,0.90,0.94,1)
    local function drawRow(row,index,ry)
        local selected=selectedRow==index
        local color=if selected then {0.09,0.25,0.34,1} else {0.055,0.085,0.12,1}
        vise.ui.draw_rect(x+18,ry,w-36,32,table.unpack(color))
        if selected then vise.ui.draw_rect(x+18,ry,3,32,0.2,0.8,0.95,1) end
        local value=if row.enabled then 0.94 else 0.40
        vise.ui.draw_text(x+32,ry+8,row.label,value,value,value,1)
        vise.ui.draw_text(x+w-185,ry+8,row.badge,0.40,0.67,0.75,1)
    end
    -- The hold switch is outside the scrolling shot list.
    drawRow(items[1],1,y+60)
    for slot=0,visible-1 do
        local index=scroll+slot
        drawRow(items[index],index,y+154+slot*36)
    end
    local fy=y+154+visible*36
    vise.ui.draw_text(x+22,fy+12,"Up / Down: choose camera    Enter: select    Backspace: close",0.68,0.77,0.84,1)
    vise.ui.draw_text(x+22,fy+34,"Every row selects one exact plan. No availability filtering.",0.45,0.62,0.72,1)
    if visible<#items-1 then vise.ui.draw_text(x+w-115,y+104,
        if selectedRow==1 then "HOLD" else string.format("%d / %d",selectedRow-1,#items-1),0.45,0.68,0.78,1) end
end
vise.ui.on_hud(function()
    if panelVisible then drawPanel() end
end)
vise.log("[VI-Cam-Manual] ready camera list + native selection | Ctrl+Alt+Home")
