'use strict';
// MCP stdio transport: one JSON-RPC message per line, stdout contains only protocol.
const readline=require('node:readline'),fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const version=require('../../package.json').version;
const schema=(properties={},required=Object.keys(properties))=>({type:'object',properties,required,additionalProperties:false});
const identifier={type:'string',pattern:'^[-a-zA-Z0-9]+$'};
const text=maxLength=>({type:'string',minLength:1,maxLength});
const range=(minimum,maximum,type='number')=>({type,minimum,maximum});
const list=(items,maxItems,minItems=0)=>({type:'array',items,minItems,maxItems});
const toggle={type:'boolean'};
const fixtureValue=schema({
 fixtureId:identifier,level:range(0,100),color:{type:'string',pattern:'^#[0-9a-fA-F]{6}$'},
 white:range(0,100),strobe:range(0,255,'integer'),
 channels:list(schema({channel:range(1,512,'integer'),value:range(0,255,'integer')}),512)
},['fixtureId']);
const step=schema({
 fade:range(0,120),hold:range(0.1,120),beats:range(1,32,'integer'),
 darkAfter:toggle,darkHold:range(0.1,120),fixtures:list(fixtureValue,512)
},[]);
const tools=[
 {name:'nulllight_status',description:'Read Art-Net/CDJ status and the active browser show: scenes, fixtures, playback and master.',inputSchema:schema(),annotations:{readOnlyHint:true}},
 {name:'nulllight_play_scene',description:'Start an existing programmed scene by its ID. This can turn on connected lights. Requires remote control enabled in the active UI.',inputSchema:schema({sceneId:identifier})},
 {name:'nulllight_blackout',description:'Set manual blackout until a scene is started or blackout is released in the UI.',inputSchema:schema()},
 {name:'nulllight_stop',description:'Stop playback and set manual blackout.',inputSchema:schema()},
 {name:'nulllight_set_master',description:'Set master brightness from 0 to 100 percent.',inputSchema:schema({level:range(0,100)})},
 {name:'nulllight_add_fixture',description:'Add one DMX fixture to the open show with output stopped. Use the actual channel order from the device manual. Moving-head channels can use PAN, PAN_FINE, TILT, TILT_FINE, PAN_SPEED, and U for other raw channels.',inputSchema:schema({
  name:text(60),address:range(1,512,'integer'),mapping:text(8192),type:{type:'string',enum:['par','panel','moving','strip','strobe','laser','fog']},
  group:text(60)
 },['name','address','mapping','type'])},
 {name:'nulllight_get_scene',description:'Read a saved scene and optionally one numbered step, including raw DMX channel values (1-based). Requires remote control enabled.',inputSchema:schema({sceneId:identifier,stepNumber:range(1,4096,'integer')},['sceneId']),annotations:{readOnlyHint:true}},
 {name:'nulllight_save_scene',description:'Create or update a scene in the open show with output stopped. Use a stable sceneId for retries. Omit steps to retain existing steps, or supply the complete ordered list to replace them.',inputSchema:schema({
  sceneId:identifier,name:text(50),bank:text(40),loop:toggle,live:toggle,steps:list(step,128,1)
 },['name'])},
 {name:'nulllight_set_step',description:'Edit a numbered step or append at step count plus one, with output stopped. Step numbers and DMX channel offsets start at 1. Replace the settings for listed fixtures and keep other fixture settings.',inputSchema:schema({
  sceneId:identifier,stepNumber:range(1,4096,'integer'),step
 })}
];
let initialized=false,ready=false;
function connection(){
 const url=new URL(process.env.NULLLIGHT_URL||'http://127.0.0.1:49365');
 if(!['http:','https:'].includes(url.protocol)||url.username||url.password||url.search||url.hash||url.pathname!=='/')throw new Error('NULLLIGHT_URL muss eine HTTP(S)-Basisadresse ohne Sitzungsschlüssel sein.');
 const keyFile=process.env.NULLLIGHT_SESSION_FILE||path.join(os.homedir(),'.local','state','nulllight','session.key');
 const token=process.env.NULLLIGHT_SESSION||fs.readFileSync(keyFile,'utf8').trim();
 if(!/^[a-f0-9]{64}$/.test(token))throw new Error('Ungültiger NullLight-Sitzungsschlüssel.');
 return {url,token};
}
async function api(route,body){
 const {url,token}=connection();
 const response=await fetch(new URL(route,url),{method:body?'POST':'GET',redirect:'error',headers:{'Content-Type':'application/json','X-Lichtpult-Session':token},body:body?JSON.stringify(body):undefined,signal:AbortSignal.timeout(6000)});
 const result=await response.json();
 if(!response.ok)throw new Error(result.error||'NullLight-Verbindung fehlgeschlagen.');
 if(result.error)throw new Error(result.error);
 return result;
}
function validate(name,args){
 const tool=tools.find(item=>item.name===name);
 if(!tool)throw new Error('Unbekanntes Werkzeug.');
 validateValue(tool.inputSchema,args,'Argumente');
}
function validateValue(rule,value,label){
 const invalid=()=>{throw new Error('Ungültiger Wert für '+label+'.');};
 switch(rule.type){
  case 'object':
   if(!value||typeof value!=='object'||Array.isArray(value))invalid();
   for(const key of rule.required)if(!Object.hasOwn(value,key))throw new Error(label+'.'+key+' fehlt.');
   for(const [key,item] of Object.entries(value)){
    if(!Object.hasOwn(rule.properties,key))throw new Error('Unbekanntes Argument: '+label+'.'+key+'.');
    validateValue(rule.properties[key],item,label+'.'+key);
   }
   break;
  case 'array':
   if(!Array.isArray(value)||value.length<rule.minItems||value.length>rule.maxItems)invalid();
   value.forEach((item,index)=>validateValue(rule.items,item,label+'['+index+']'));
   break;
  case 'string':
   if(typeof value!=='string'||value.trim().length<(rule.minLength??0)||value.length>(rule.maxLength??Infinity)||
      (rule.pattern&&!new RegExp(rule.pattern).test(value))||(rule.enum&&!rule.enum.includes(value)))invalid();
   break;
  case 'boolean':
   if(typeof value!=='boolean')invalid();
   break;
  default:
   if(!Number.isFinite(value)||value<rule.minimum||value>rule.maximum||
      (rule.type==='integer'&&!Number.isInteger(value)))invalid();
 }
}
async function handle(request){
 if(!request||request.jsonrpc!=='2.0'||typeof request.method!=='string'||Array.isArray(request))return {jsonrpc:'2.0',id:request?.id??null,error:{code:-32600,message:'Invalid Request'}};
 if(!Object.hasOwn(request,'id')){
  if(request.method==='notifications/initialized'&&initialized)ready=true;
  return null;
 }
 const reply=result=>({jsonrpc:'2.0',id:request.id,result});
 const fail=(code,message)=>({jsonrpc:'2.0',id:request.id,error:{code,message}});
 if(request.method==='initialize'){
  if(initialized)return fail(-32600,'Already initialized');
  if(typeof request.params?.protocolVersion!=='string')return fail(-32602,'protocolVersion required');
  initialized=true;
  return reply({protocolVersion:'2025-06-18',capabilities:{tools:{listChanged:false}},serverInfo:{name:'nulllight',version},instructions:'Read status before controlling the show. Remote control must be enabled in the active NullLight UI. Stop hardware output before programming. Playback commands can affect connected lights.'});
 }
 if(request.method==='ping')return reply({});
 if(!ready)return fail(-32000,'Initialize first');
 if(request.method==='tools/list')return reply({tools});
 if(request.method==='tools/call'){
  try{
   const {name,arguments:args={}}=request.params||{};validate(name,args);
   const result=name==='nulllight_status'?await api('/api/control/status'):await api('/api/control',{action:name.replace('nulllight_',''),args});
   return reply({content:[{type:'text',text:JSON.stringify(result)}],isError:false});
  }catch(error){return reply({content:[{type:'text',text:error.message}],isError:true});}
 }
 return fail(-32601,'Method not found');
}
if(require.main===module){
 const input=readline.createInterface({input:process.stdin,crlfDelay:Infinity});
 const write=value=>{if(value)process.stdout.write(JSON.stringify(value)+'\n');};
 input.on('line',line=>{
  if(Buffer.byteLength(line)>65536){write({jsonrpc:'2.0',id:null,error:{code:-32600,message:'Request too large'}});return;}
  let request;try{request=JSON.parse(line);}catch{write({jsonrpc:'2.0',id:null,error:{code:-32700,message:'Parse error'}});return;}
  handle(request).then(write).catch(()=>write({jsonrpc:'2.0',id:request?.id??null,error:{code:-32603,message:'Internal error'}}));
 });
}
module.exports={handle,validate,tools};
