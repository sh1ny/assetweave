import * as T from 'three';
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js';
import {EXRLoader} from 'three/addons/loaders/EXRLoader.js';
import {OrbitControls} from 'three/addons/controls/OrbitControls.js';

const host=chrome.webview;
const send=value=>host.postMessage(value);
const next=()=>new Promise(resolve=>requestAnimationFrame(resolve));
const canvas=document.createElement('canvas');
const status=document.createElement('pre');
document.body.style.margin='0';
canvas.style.width='100vw';canvas.style.height='100vh';canvas.style.display='block';
document.body.append(status,canvas);
let renderer,controls,light,scene,mixer,walk,framing,manual=false,playing=false;
const heads=[],denials=new Set();
const camera=new T.PerspectiveCamera(45,16/9);
const glInfo=()=>{
  const gl=renderer.getContext(), ext=gl.getExtension('WEBGL_debug_renderer_info');
  return ext?gl.getParameter(ext.UNMASKED_RENDERER_WEBGL):'unknown';
};
function draw(){renderer.render(scene,camera);}
function pose([x,y,z,d],angle){
  controls.target.set(x,y,z);
  camera.near=d/100;camera.far=d*10;camera.updateProjectionMatrix();
  camera.position.set(x+d*Math.sin(angle),y,z+d*Math.cos(angle));
  controls.update();
}
function close(){
  playing=manual=false;
  if(controls) controls.enabled=false;
  mixer?.stopAllAction();
  heads.length=0;
  const resources=new Set();
  scene?.traverse(o=>{
    if(o.geometry) resources.add(o.geometry);
    if(o.skeleton) resources.add(o.skeleton);
    if(o.material) for(const m of [].concat(o.material)){
      resources.add(m);
      for(const value of Object.values(m)) if(value?.isTexture) resources.add(value);
    }
  });
  for(const item of resources){item.dispose();item.image?.close?.();}
  scene=mixer=walk=null;
  renderer?.renderLists.dispose();renderer?.clear();
}
function fail(e){
  close();status.textContent=String(e);status.hidden=false;
  send({error:String(e)});
}
function guard(buffer){
  let json;
  try {
    const n=new DataView(buffer).getUint32(12,true);
    json=JSON.parse(new TextDecoder().decode(new Uint8Array(buffer,20,n)));
  }catch{return;}
  if(json.accessors?.some(a=>a.count>=2147483647)) throw Error('Unsafe accessor count');
}
async function open(buffer,q){
  close();status.hidden=true;
  guard(buffer);
  const manager=new T.LoadingManager();
  let error;
  manager.onError=url=>{error=Error('Missing texture or buffer: '+url);};
  // Only accept URLs minted inside this parse, never a blob URI in the GLB.
  const urls=new Set(), create=URL.createObjectURL;
  URL.createObjectURL=blob=>{const url=create.call(URL,blob);urls.add(url);return url;};
  manager.setURLModifier(url=>{
    if(urls.has(url))return url;
    manager.itemError(url);throw error;
  });
  let model;
  try {model=await new GLTFLoader(manager).parseAsync(buffer,'');}
  finally {URL.createObjectURL=create;for(const url of urls)URL.revokeObjectURL(url);}
  scene=new T.Scene();scene.environment=light;scene.add(model.scene);
  if(error) throw error;
  model.scene.traverse(o=>{
    if(o.isLight)o.visible=false;
    if(o.morphTargetDictionary?.Angry!==undefined)heads.push(o);
  });
  const animation=T.AnimationClip.findByName(model.animations,'Walk');
  if(animation){mixer=new T.AnimationMixer(model.scene);walk=mixer.clipAction(animation);walk.play();mixer.update(0);}
  framing=q.frame;
  if(!framing){
    const sphere=new T.Box3().setFromObject(model.scene).getBoundingSphere(new T.Sphere());
    framing=[...sphere.center.toArray(),sphere.radius*3];
  }
  pose(framing,0);
  const start=performance.now();await renderer.compileAsync(scene,camera);
  const compileMs=performance.now()-start;
  draw();await next();await next();
  return {loaded:true,compileMs,duration:animation?.duration??0,heads:heads.length};
}
async function play(stride){
  if(!walk)throw Error('Walk missing');
  if(playing)return;
  playing=true;
  let start=await next(),last=start;
  while(playing){
    const t=await next();if(!playing)break;
    mixer.update((t-last)/1000);last=t;draw();
    if(stride && t-start>=walk.getClip().duration*1000)playing=false;
  }
}
function morph(weight){
  if(!heads.length)throw Error('Angry morph missing');
  for(const h of heads)h.morphTargetInfluences[h.morphTargetDictionary.Angry]=weight;
}
async function command(q){
  manual=controls.enabled=playing=false;
  switch(q.op){
    case 'manual':manual=controls.enabled=true;return {manual};
    case 'close':close();return {closed:true};
    case 'probes':return {denials:[...denials]};
    case 'orbit':{
      const frames=[],start=await next();
      for(let t=await next();t-start<10000;t=await next()){
        pose(framing,2*Math.PI*(t-start)/10000);draw();frames.push(Math.round(t*1000));
      }
      return {frames};
    }
    case 'stride':await play(true);break;
    case 'shot':
      pose(q.frame??framing,q.angle);
      if(q.seek!=null)mixer.setTime(q.seek*walk.getClip().duration);
      if(q.weight!=null)morph(q.weight);
      break;
    default:throw Error('Unknown command');
  }
  draw();return {clock:walk?.time,png:canvas.toDataURL().split(',')[1]};
}
function probe(){
  document.addEventListener('securitypolicyviolation',e=>{
    if(e.effectiveDirective!=='connect-src')return;
    if(e.blockedURI.startsWith('https://probe.invalid'))denials.add('https');
    if(e.blockedURI.startsWith('wss://probe.invalid'))denials.add('wss');
  });
  fetch('https://probe.invalid/test').catch(()=>{});
  try{new WebSocket('wss://probe.invalid/test');}catch{}
  location.assign('https://navigation.invalid/');
}
host.addEventListener('message',e=>command(e.data).then(send,fail));
host.addEventListener('sharedbufferreceived',async e=>{
  const buffer=e.getBuffer();
  try {
    if(e.additionalData.op==='light'){
      const data=new EXRLoader().parse(buffer);
      light=new T.DataTexture(data.data,data.width,data.height,data.format,data.type);
      light.minFilter=light.magFilter=T.LinearFilter;
      light.colorSpace=data.colorSpace;light.mapping=T.EquirectangularReflectionMapping;light.needsUpdate=true;
      probe();send({started:true,adapter:glInfo()});
    }else send(await open(buffer,e.additionalData));
  }catch(error){fail(e.additionalData.op==='light'?'SETUP light: '+error:error);}
  finally{host.releaseBuffer(buffer);}
});
window.addEventListener('keydown',e=>{
  if(e.key==='Escape'){send('quit');return;}
  if(!manual)return;
  switch(e.key.toLowerCase()){
    case 'r':pose(framing,0);break;
    case 'p':if(walk)play(false);break;
    case 's':playing=false;break;
    case '1':case '3':if(walk){playing=false;mixer.setTime(walk.getClip().duration*Number(e.key)/4);}break;
    case 'm':if(heads.length)morph(1-heads[0].morphTargetInfluences[heads[0].morphTargetDictionary.Angry]);break;
  }
  draw();
});
try {
  renderer=new T.WebGLRenderer({canvas});renderer.setSize(1280,720,false);
  renderer.setClearColor(0x555555);renderer.toneMapping=T.NeutralToneMapping;
  renderer.outputColorSpace=T.SRGBColorSpace;
  controls=new OrbitControls(camera,canvas);controls.enableZoom=controls.enablePan=controls.enabled=false;
  controls.addEventListener('change',()=>{if(manual)draw();});
  send('ready');
}catch(e){fail(e);}
