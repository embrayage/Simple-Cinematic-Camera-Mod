// Explicit authored plans; no availability probes and no random group selection.
// BASE and PLAN_DEFINITIONS are supplied only after PE/build verification.
const RV={manager:0x98c1478,controllerVt:0x65b03d0,update:0x1b123f0,
 reset:0x5a08b80,valid:0x15adb50,timer:0x5069db0,frameChoice:0x5a08ed0,
 staticChoice:0x419da20,clipLookup:0x421cb00,clipExclusion:0x15a6af0};
const knownNodes=new Set([0x65b08e0,0x65b0cc0]);
const knownCameras=new Set([0x65ae550,0x65af050,0x65ae8f0,0x65ae420]);
const plans=PLAN_DEFINITIONS.slice().sort((a,b)=>a.id-b.id);
if (!plans.length || plans.length>64) throw new Error('Invalid explicit plan catalog');
const planMap=new Map(plans.map(plan=>[plan.id,plan]));
const clipHashes=new Set(plans.filter(plan=>plan.kind==='static').map(plan=>plan.hash));
const zero=ptr(0), bridge=Memory.alloc(8192);
bridge.writeByteArray(new Uint8Array(8192));
let pending=null,preparing=null,forced=null,holdMode=false,busy=false,serial=0,revision=0,heartbeat=0;
let lastRoot=zero,lastActive=-1,why='';
// Frame cameras the engine rejects for the current scene would otherwise be forced to render and can show an empty view.
// Set to false to restore the previous behaviour of forcing them anyway.
const REQUIRE_ELIGIBLE_FRAMES=true;
let result={state:'idle',message:'Choose an exact plan'};
const staticSelections=new Map(),staticStacks=new Map();
const hooks=[];
function pointer(address){return address.readPointer();}
function context(){
 const manager=pointer(BASE.add(RV.manager));if(manager.isNull())return null;
 const request=pointer(manager.add(0x298));if(request.isNull())return null;
 const root=pointer(request.add(0x18));
 if(root.isNull()||!pointer(root).equals(BASE.add(RV.controllerVt)))return null;
 const count=root.add(0x44).readU32();if(count>64)return null;
 return {manager,root,count,list:pointer(root.add(0x48)),cinematic:!!(manager.add(0x3f6).readU8()&1)};
}
function currentNode(root){
 let node=pointer(root.add(0xe8));if(!node.isNull())return node;
 if(root.add(0xf0).readU8()&1)return pointer(root.add(0xe0));
 const index=root.add(0xd0).readS32(),count=root.add(0x44).readU32();
 return index>=0&&index<count&&count<=64?pointer(pointer(root.add(0x48)).add(index*8)):zero;
}
function cameraType(camera){
 if(camera.isNull())return null;
 const value=pointer(camera).sub(BASE).toUInt32();return knownCameras.has(value)?value:null;
}
function forceMatches(camera){
 if(!holdMode||!forced||!camera.equals(forced.camera))return false;
 try{
  const c=context(),plan=planMap.get(forced.plan),shot=staticSelections.get(forced.node.toString());
  if(plan.kind==='static'&&shot&&shot.hash!==plan.hash)return false;
  return !!c&&c.cinematic&&c.root.equals(forced.root)&&currentNode(c.root).equals(forced.node)
   &&pointer(forced.node.add(0x18)).equals(camera)&&cameraType(camera)!==null
   &&pointer(camera.add(0x10)).equals(forced.definition);
 }catch(_){return false;}
}
function clearForce(){
 if(forced&&forced.changedRender&&!forced.naturalValid){
  try{if(pointer(forced.node.add(0x18)).equals(forced.camera)&&pointer(forced.camera.add(0x10)).equals(forced.definition))
   forced.camera.add(0x29c).writeU8(forced.camera.add(0x29c).readU8()&0xfe);}catch(_){}
 }
 forced=null;
}
function adopt(c,node,camera,plan,naturalValid){
 clearForce();forced={root:c.root,node,camera,definition:pointer(camera.add(0x10)),plan:plan.id,
  naturalValid:!!naturalValid,changedRender:false,overrides:0};
 if(!naturalValid){camera.add(0x29c).writeU8(camera.add(0x29c).readU8()|1);forced.changedRender=true;}
}
function findActive(c){
 if(!c||!c.cinematic)return -1;
 const node=currentNode(c.root);if(node.isNull())return -1;
 if(forced&&forceMatches(pointer(node.add(0x18))))return forced.plan;
 let group=-1;for(let i=0;i<c.count;i++)if(pointer(c.list.add(i*8)).equals(node)){group=i;break;}
 if(group<0)return -1;
 if(pointer(node).equals(BASE.add(0x65b0cc0))){
  const selected=staticSelections.get(node.toString());
  if(selected){const plan=plans.find(p=>p.kind==='static'&&p.hash===selected.hash);if(plan)return plan.id;}
 }else{
  let choices=plans.filter(p=>p.kind==='frame'&&p.group===group);
  if(choices.length!==1)choices=plans.filter(p=>p.kind==='frame'&&hasVariant(node,p.hash)>=0);
  if(choices.length===1)return choices[0].id;
 }
 return -1;
}
function catalog(){
 let c=null;try{c=context();}catch(_){}
 if(c&&c.cinematic&&c.count>0)lastRoot=c.root;
 let active=-1;try{active=findActive(c);}catch(_){}
 if(active>=0)lastActive=active;
 if(result.state==='prepared'&&c){
  try{const node=currentNode(c.root),camera=pointer(c.manager.add(0x230));
   if(!node.isNull()&&camera.toString()===result.camera&&pointer(node.add(0x18)).equals(camera))
    result={...result,state:'selected',message:'Exact plan active'};}catch(_){}
 }
 return {available:true,controller:(c?c.root:lastRoot).toString(),cinematic:!!c&&c.cinematic,
  cameras:plans.map(plan=>({index:plan.id,label:plan.label,supported:true,active:plan.id===active,
   status:plan.id===active?'Active':'Select',node:'0x0',type_rva:null,key:plan.key,group:plan.group,kind:plan.kind})),
  selection:result,checking:0,forced_index:forced?forced.plan:-1,eligibility_overrides:forced?forced.overrides:0};
}
function queue(index,_expectedRoot){
 if(!Number.isInteger(index)||!planMap.has(index))throw new Error('Unknown exact plan');
 holdMode=true;
 why='';
 pending={serial:++serial,plan:planMap.get(index),queued:Date.now(),nextAttempt:0,attempts:0};
 result={serial,state:'queued',index,message:'Preparing '+pending.plan.label};return result;
}
const resetTimer=new NativeFunction(BASE.add(RV.reset),'void',['pointer'],{traps:'all'});
const validCamera=new NativeFunction(BASE.add(RV.valid),'bool',['pointer'],{traps:'all'});
const cameraLibrary=new NativeFunction(BASE.add(0x4ed2680),'pointer',[]);
const currentPlayer=new NativeFunction(BASE.add(0x4f96b80),'pointer',[]);
const modelCameraData=new NativeFunction(BASE.add(0x4eb3780),'pointer',['uint']);
const currentVehicle=new NativeFunction(BASE.add(0x520d610),'pointer',[]);
const seatForActor=new NativeFunction(BASE.add(0x50e1d70),'int',['pointer','pointer']);
const offsetForSeat=new NativeFunction(BASE.add(0x4db6390),'pointer',['pointer','uint']);
function attachmentForCurrentActor(){
 const actor=currentPlayer();if(actor.isNull())return 0;
 const data=modelCameraData(actor.add(0x9c).readU32());if(data.isNull())return 0;
 const vehicle=currentVehicle(),map=data.add(0x40);
 if(!vehicle.isNull()){
  const seat=seatForActor(data,vehicle);
  if(seat>=0&&seat<64&&!offsetForSeat(map,seat).isNull())return seat;
 }
 for(let seat=0;seat<16;seat++)if(!offsetForSeat(map,seat).isNull())return seat;
 return 0;
}
// Re-enable this script's nested interceptors: they choose the exact variant
// and bypass only its contextual clip exclusion, instead of a random group.
function callNode(node,slot){new NativeFunction(pointer(pointer(node).add(slot)),'void',['pointer'],{traps:'all'})(node);}
function hasVariant(node,hash){
 try{const spec=pointer(node.add(0x38)),count=spec.add(0x40).readU16(),array=pointer(spec.add(0x38));
  if(count>256)return -1;for(let i=0;i<count;i++)if(array.add(i*4).readU32()===hash)return i;}catch(_){}
 return -1;
}
// The engine's cinematic list layout changes with the scene (observed counts 4, 5 and 10), so the authored
// group index is only a hint: find the node of the right kind (and, for frames, holding the hash) in the live list.
function resolveGroup(c,plan){
 const want=BASE.add(plan.kind==='static'?0x65b0cc0:0x65b08e0);
 const ok=i=>{const n=pointer(c.list.add(i*8));return !n.isNull()&&pointer(n).equals(want)&&(plan.kind==='static'||hasVariant(n,plan.hash)>=0);};
 if(plan.group<c.count&&ok(plan.group))return plan.group;
 for(let i=0;i<c.count;i++)if(ok(i))return i;
 why='no '+(plan.kind==='static'?'static':'matching frame')+' node in the current list of '+c.count+' groups';return -1;
}
function activate(c,request){
 const plan=request.plan;const group=resolveGroup(c,plan);if(group<0)return false;
 const node=pointer(c.list.add(group*8)),old=currentNode(c.root);
 if(node.isNull()||old.isNull()||!knownNodes.has(pointer(node).sub(BASE).toUInt32())
  ||!knownNodes.has(pointer(old).sub(BASE).toUInt32())||cameraType(pointer(old.add(0x18)))===null){
  try{why='nodes: target '+(node.isNull()?'null':pointer(node).sub(BASE).toString(16))+' current '+(old.isNull()?'null':pointer(old).sub(BASE).toString(16))+' curcam '+(cameraType(pointer(old.add(0x18)))===null?'unknown':'ok')+' count '+c.count;}catch(_){why='nodes check failed';}
  return false;}
 if(plan.kind==='static'&&!pointer(node).equals(BASE.add(0x65b0cc0))){why='group '+plan.group+' node is '+pointer(node).sub(BASE).toString(16)+' not a static node, count '+c.count;return false;}
 if(plan.kind==='frame'&&!pointer(node).equals(BASE.add(0x65b08e0))){why='group '+plan.group+' node is '+pointer(node).sub(BASE).toString(16)+' not a frame node, count '+c.count;return false;}
 let variant=0;
 if(plan.kind==='frame'){
  const spec=pointer(node.add(0x38)),count=spec.add(0x40).readU16(),array=pointer(spec.add(0x38));variant=-1;
  if(count>256){why='variant count '+count;return false;}
  for(let i=0;i<count;i++)if(array.add(i*4).readU32()===plan.hash){variant=i;break;}
  if(variant<0){why='frame hash not in this node ('+count+' variants)';return false;}
 }
 const candidateIndex=c.root.add(0xd8).readS32();
 if(candidateIndex>=0&&candidateIndex<c.count){
  const candidate=pointer(c.list.add(candidateIndex*8));
  if(!candidate.isNull()&&!candidate.equals(old)&&!candidate.equals(node)&&knownNodes.has(pointer(candidate).sub(BASE).toUInt32())){
   callNode(candidate,0x70);c.root.add(0xd8).writeS32(-1);
  }
 }
 const previousIndex=c.root.add(0xd0).readS32(),same=old.equals(node);
 // Rebuild even the same group: the exact requested asset, never a random retry.
 if(same)clearForce();
 if(same||!pointer(node.add(0x18)).isNull())callNode(node,0x70);
 const previousOverride=plan.kind==='static'?node.add(0x60).readU32():0;
 preparing={node,kind:plan.kind,variant,hash:plan.hash,thread:Process.getCurrentThreadId(),exclusionTable:zero};
 if(plan.kind==='static'){
  const library=cameraLibrary();if(!library.isNull())preparing.exclusionTable=pointer(library.add(0x1a8));
 }
 const attachment=plan.kind==='static'?attachmentForCurrentActor():0;
 try{
  if(plan.kind==='static'){node.add(0x38).writeS32(attachment);node.add(0x60).writeU32(plan.hash);}
  callNode(node,0x68);
 }finally{
  if(plan.kind==='static')node.add(0x60).writeU32(previousOverride);
  preparing=null;
 }
 const camera=pointer(node.add(0x18));
 if(cameraType(camera)===null){why='engine built no usable camera (camera '+(camera.isNull()?'null':'unknown type')+')';if(!camera.isNull())callNode(node,0x70);return false;}
 resetTimer(node);
 const naturalValid=!!validCamera(camera); // Updates pose; a negative eligibility result is NOT a veto.
 if(REQUIRE_ELIGIBLE_FRAMES&&plan.kind==='frame'&&!naturalValid){
  // Refuse before touching the live camera: keep the current shot and report it instead of forcing a bad view.
  callNode(node,0x70);
  result={serial:request.serial,state:'unavailable',index:plan.id,message:'This camera does not fit the current scene (engine eligibility check failed); the previous camera was kept'};
  if(pending===request)pending=null;return false;
 }
 if(!same){clearForce();callNode(old,0x70);}
 c.root.add(0xd4).writeS32(previousIndex);c.root.add(0xd0).writeS32(group);
 c.root.add(0xd8).writeS32(-1);c.root.add(0xe8).writePointer(zero);
 c.root.add(0xf0).writeU8(c.root.add(0xf0).readU8()&0xfe);
 adopt(c,node,camera,plan,naturalValid);
 if(plan.kind==='static')staticSelections.set(node.toString(),{hash:plan.hash,anchor:attachment});
 result={serial:request.serial,state:'prepared',index:plan.id,message:'Activating '+plan.label,
  camera:camera.toString(),key:plan.key,asset:plan.asset??null,attachment:plan.kind==='static'?attachment:null,native_eligible:naturalValid};
 send({kind:'exact-plan-selection',...result});return true;
}
function guard(rva,bytes){const actual=new Uint8Array(BASE.add(rva).readByteArray(bytes.length));
 if(!bytes.every((value,index)=>actual[index]===value))throw new Error('Unexpected engine code at '+rva.toString(16));}
guard(RV.update,[0x41,0x57,0x41,0x56,0x41,0x55,0x41,0x54,0x56,0x57,0x55,0x53,0x48,0x83,0xec,0x38]);
hooks.push(Interceptor.attach(BASE.add(RV.frameChoice),{
 onEnter(args){this.chosen=preparing&&preparing.kind==='frame'&&preparing.node.equals(args[0])?preparing.variant:null;},
 onLeave(retval){if(this.chosen!==null)retval.replace(this.chosen);}
}));
hooks.push(Interceptor.attach(BASE.add(RV.staticChoice),{
 onEnter(args){this.thread=Process.getCurrentThreadId();this.node=args[0];
  let stack=staticStacks.get(this.thread);if(!stack){stack=[];staticStacks.set(this.thread,stack);}stack.push({node:this.node,hash:null});},
 onLeave(){const stack=staticStacks.get(this.thread),entry=stack&&stack.pop();
  if(entry&&entry.hash!==null)staticSelections.set(entry.node.toString(),{hash:entry.hash,anchor:entry.node.add(0x38).readS32()});}
}));
hooks.push(Interceptor.attach(BASE.add(RV.clipLookup),{
 onEnter(args){const stack=staticStacks.get(Process.getCurrentThreadId());this.frame=stack&&stack.length?stack[stack.length-1]:null;
  this.hash=args[1].toUInt32();},
 onLeave(retval){if(this.frame&&!retval.isNull()&&clipHashes.has(this.hash))this.frame.hash=this.hash;}
}));
hooks.push(Interceptor.attach(BASE.add(RV.clipExclusion),{
 onEnter(){const stack=staticStacks.get(Process.getCurrentThreadId());
  this.bypass=!!preparing&&preparing.kind==='static'&&this.returnAddress.equals(BASE.add(0x419dbb1))
   &&!!stack&&stack.length>0&&stack[stack.length-1].node.equals(preparing.node);},
 onLeave(retval){if(this.bypass)retval.replace(0);}
}));
hooks.push(Interceptor.attach(BASE.add(RV.valid),{
 onEnter(args){this.camera=args[0];},
 onLeave(retval){
  if(forceMatches(this.camera)){
   if(retval.toInt32()!==0)forced.naturalValid=true;
   else{this.camera.add(0x29c).writeU8(this.camera.add(0x29c).readU8()|1);forced.changedRender=true;forced.overrides++;retval.replace(1);}
  }
 }
}));
hooks.push(Interceptor.attach(BASE.add(RV.timer),{
 onEnter(args){this.node=args[0];},
 onLeave(retval){if(holdMode&&forced&&this.node.equals(forced.node)&&forceMatches(forced.camera))retval.replace(0);}
}));
hooks.push(Interceptor.attach(BASE.add(RV.update),{
 onEnter(args){this.root=args[0];},
 onLeave(){
  if(!pending||busy)return;busy=true;
  try{const c=context(),now=Date.now();
   if(!c||!c.cinematic||!c.root.equals(this.root)||now<pending.nextAttempt)return;
   const request=pending;request.attempts++;request.nextAttempt=now+200;
   if(activate(c,request)&&pending===request)pending=null;
  }catch(error){result={serial:pending?pending.serial:serial,state:'error',message:String(error)};pending=null;}
  finally{busy=false;}
 }
}));
function publish(){
 if(pending&&Date.now()-pending.queued>8000){result={serial:pending.serial,state:'error',index:pending.plan.id,
  message:'The engine has not created this plan yet; choose it again to retry [why: '+(why||'activate not reached')+']'};pending=null;}
 const snapshot=catalog(),rows=snapshot.cameras;revision+=2;bridge.writeU32(revision-1);
 bridge.add(4).writeU32(0x56494332);bridge.add(8).writeU32(2);bridge.add(12).writeU32(1|(snapshot.cinematic?2:0));
 bridge.add(16).writeU32(rows.length);bridge.add(20).writeS32(rows.find(row=>row.active)?.index??-1);
 const states={idle:0,queued:1,prepared:2,selected:3,error:5};bridge.add(24).writeU32(states[result.state]??5);
 bridge.add(28).writeS32(result.index??-1);bridge.add(32).writePointer(ptr(snapshot.controller));
 bridge.add(40).writeU32(++heartbeat);bridge.add(44).writeU32(result.serial??0);
 bridge.add(48).writeByteArray(new Uint8Array(184));bridge.add(48).writeUtf8String((result.message??'Choose an exact plan').slice(0,175));
 bridge.add(232).writeU32(typeof BRIDGE_TOKEN==='undefined'?0:BRIDGE_TOKEN);
 rows.forEach((row,index)=>{const a=bridge.add(240+index*80);a.writeS32(row.index);a.add(4).writeU32(1|(row.active?2:0));
  a.add(8).writeByteArray(new Uint8Array(48));a.add(8).writeUtf8String(row.label.slice(0,46));
  a.add(56).writePointer(zero);a.add(64).writePointer(zero);a.add(72).writeU32(0);});
 bridge.writeU32(revision);
}
const publisher=setInterval(publish,200);publish();
rpc.exports={snapshot:catalog,select:queue,bridge(){return bridge.toString();},scan(){publish();return true;},
 setHold(value){holdMode=!!value;if(!holdMode){pending=null;clearForce();}},
 next(){const c=context();let active=-1;try{active=findActive(c);}catch(_){}
  const at=plans.findIndex(p=>p.id===(active>=0?active:lastActive));return queue(plans[(at+1)%plans.length].id,'');},
 cancel(){pending=null;result={state:'error',message:'Selection cancelled'};publish();},
 dispose(){clearInterval(publisher);pending=null;clearForce();holdMode=false;for(const hook of hooks)hook.detach();bridge.add(12).writeU32(0);}
};
send({kind:'explicit-plan-selector-ready',count:plans.length});
