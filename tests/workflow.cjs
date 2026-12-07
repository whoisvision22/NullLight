const fs=require('fs');let source=fs.readFileSync('tests/workspace.cjs','utf8');
source+=String.raw`
const memory=new Map();context.localStorage={getItem:key=>memory.get(key)||null,setItem:(key,value)=>memory.set(key,value)};
run('data={lights:[{id:"p1",name:"PAR",address:1,mode:"RGB",mapping:"D,R,G,B",visualType:"par",position:{x:.5,y:.5},height:2}],scenes:[{id:"s1",name:"Test",live:true,loop:true,steps:[{fade:0,hold:2,values:{p1:{color:"#ff0000",level:100}}},{fade:0,hold:3,values:{p1:{color:"#0000ff",level:100}}}]}],stage:{width:12,depth:8},layoutVersion:1};editing="s1";stepIndex=0;setupDraft=null;loadSetupStep();setupSelection.clear();setupSelection.add("p1");historyPast=[];historyFuture=[];workflowBaseline=workflowSnapshot();outputState.enabled=false;tab=3;render()');
let program=nodes.get('#screen').innerHTML;assert.equal((program.match(/class="scene-picker-list"/g)||[]).length,1);assert(!program.includes('id="setup-scene"'));assert(!program.includes('id="control-scene"'));assert(program.includes('step-color-dots'));assert(program.includes('data-program-step="1"'));
run('applySetupValue("color","#00ff00")');assert.equal(run('stepIsDirty()'),true);assert.equal(run('current().steps[0].values.p1.color'),'#ff0000');assert(nodes.get('#workflow-bar').innerHTML.includes('Step geändert'));
run('historyMove()');assert.equal(run('setupDraft.values.p1.color'),'#ff0000');run('historyMove(true)');assert.equal(run('setupDraft.values.p1.color'),'#00ff00');
run('data.lights[0].position={x:.2,y:.3};save()');run('historyMove()');assert.equal(run('data.lights[0].position.x'),.5);run('historyMove(true)');assert.equal(run('data.lights[0].position.x'),.2);
run('removeFixture("p1")');assert.equal(run('data.lights.length'),0);run('historyMove()');assert.equal(run('data.lights[0].id'),'p1');assert.equal(run('setupDraft.values.p1.color'),'#00ff00');
run('reorderProgramStep(0,1)');assert.equal(run('current().steps[0].hold'),3);assert.equal(run('setupDraft.values.p1.color'),'#00ff00');run('reorderProgramStep(1,1,true)');assert.equal(run('current().steps.length'),3);assert.equal(run('current().steps[1].values.p1.color'),'#00ff00');
run('addFixtureBatch({name:"PAR",mode:"RGB",address:10,mapping:"D,R,G,B",visualType:"par",group:""},3);save()');assert.equal(run('data.lights.map(light=>light.address).join(",")'),'1,10,14,18');assert.throws(()=>run('addFixtureBatch({name:"X",mode:"RGB",address:510,mapping:"R,G,B",visualType:"par"},2)'));assert.equal(run('data.lights.length'),4);assert.throws(()=>run('addFixtureBatch({name:"X",mode:"RGB",address:12,mapping:"R,G,B",visualType:"par"},1)'));assert.equal(run('data.lights.length'),4);
run('createBackup("Testbackup")');assert.equal(run('readBackups()[0].show.scenes[0].steps[1].values.p1.color'),'#00ff00');const backup=run('readBackups()[0].id');run('data.lights[0].name="Geändert";save()');run('restoreBackup('+JSON.stringify(backup)+')');assert.equal(run('data.lights[0].name'),'PAR');run('historyMove()');assert.equal(run('data.lights[0].name'),'Geändert');
run('outputState.enabled=true');assert.throws(()=>run('restoreBackup('+JSON.stringify(backup)+')'));const name=run('data.lights[0].name');run('historyMove()');assert.equal(run('data.lights[0].name'),name);run('outputState.enabled=false;for(let i=0;i<15;i++)createBackup("Manuell "+i)');assert.equal(run('readBackups().length'),10);
run('data.showSceneNames=true;tab=2;render()');assert(nodes.get('#screen').innerHTML.includes('perform-scene-name'));assert.equal(run('validateShow(data).showSceneNames'),true);
run('outputState={enabled:false,error:null};override="";refreshWorkflow()');assert(nodes.get('#status').textContent.includes('Nur Vorschau'));run('override="black";refreshWorkflow()');assert(nodes.get('#status').textContent.includes('BLACKOUT'));run('override="";outputState.error="lost";refreshWorkflow()');assert(nodes.get('#status').textContent.includes('Verbindung verloren'));
run('updateOutputStatus({enabled:true,subscribed:false,missingUniverses:[2,4]})');
assert(nodes.get('#status').textContent.includes('Warte auf Universen'));
assert(run('connectionNotice(outputState)').includes('2, 4'));
run('updateOutputStatus({enabled:true,subscribed:true,missingUniverses:[]})');
assert(nodes.get('#status').textContent.includes('DMX-Ausgabe aktiv'));

run('outputState={enabled:false,error:null};override="";tab=3;data.scenes[0].bank="Bank A";const other={...copy(data.scenes[0]),id:"s2",bank:"Bank B",name:"Zweite Szene"};data.scenes.push(other);editing=data.scenes[0].id;stepIndex=0;loadSetupStep();setupSelection.add("p1");applySetupValue("color","#123456");selectProgrammingBank("Bank B")');assert.equal(run('current().id'),'s2');run('selectProgrammingScene("s1")');assert.equal(run('setupDraft.values.p1.color'),'#123456');run('createProgrammingScene("Bank B")');assert.equal(run('current().bank'),'Bank B');assert.equal(run('current().live'),false);assert.equal(run('current().steps.length'),1);run('render()');assert.equal((nodes.get('#screen').innerHTML.match(/id="publish-form"/g)||[]).length,1);assert(nodes.get('#screen').innerHTML.includes('id="program-bank"'));assert(nodes.get('#screen').innerHTML.includes('Szene in dieser Bank speichern'));

run('tab=3;render()');assert.equal((nodes.get('#screen').innerHTML.match(/data-action="program-slot:/g)||[]).length,48);assert(nodes.get('#screen').innerHTML.includes('program-slot:48'));
run('selectProgrammingSlot(48)');assert.equal(run('performanceNumber(current())'),48);assert.equal(run('current().buttonNumber'),48);assert.equal(run('current().live'),false);const count=run('data.scenes.length'),slotId=run('current().id');run('selectProgrammingSlot(48)');assert.equal(run('current().id'),slotId);assert.equal(run('data.scenes.length'),count);run('selectProgrammingSlot(49)');assert.equal(run('data.scenes.length'),count);

const remote=(action,args)=>run('executeRemote('+JSON.stringify({action,args})+')');
const moving={name:'Mover 1',type:'moving',address:100,mapping:'PAN,PAN_FINE,TILT,TILT_FINE,D,R,G,B,W,U'};
run('remoteEnabled=true;outputState.enabled=true');
assert.throws(()=>remote('add_fixture',moving),/DMX-Ausgabe stoppen/);
run('outputState.enabled=false');
const mover=remote('add_fixture',moving).fixture;
assert.equal(mover.mapping,moving.mapping);
assert.throws(()=>remote('add_fixture',{...moving,address:103}),/Überschneidung/);
const look={sceneId:'moving-look',name:'Moving Heads',live:true,bank:'Test',steps:[{
 fade:1,hold:3,fixtures:[{fixtureId:mover.id,color:'#8010ff',level:50,white:23,channels:[
  {channel:1,value:120},{channel:2,value:64},{channel:3,value:81},{channel:4,value:7},{channel:10,value:206}
 ]}]
}]};
assert.equal(remote('save_scene',look).stepCount,1);
const saved=remote('get_scene',{sceneId:look.sceneId,stepNumber:1});
assert.equal(saved.step.fixtures[0].channels[4].channel,10);
assert.equal(saved.step.fixtures[0].channels[4].value,206);
const output=mode=>Array.from(run('encodeFrame(data.scenes.find(scene=>scene.id==="moving-look").steps[0],'+JSON.stringify(mode)+',100).slice(99,109)'));
assert.deepEqual(output('').slice(0,5),[120,64,81,7,128]);
assert.deepEqual(output('white').slice(0,4),[120,64,81,7]);
assert(output('black').every(value=>value===0));
assert.deepEqual(Array.from(run('const from=Array(512).fill(0),to=Array(512).fill(0);from[100]=255;to[99]=1;to[100]=1;interpolateDmx(from,to,0.5).slice(99,101)')),[1,0]);
assert.equal(remote('set_step',{sceneId:look.sceneId,stepNumber:2,step:{hold:4}}).stepCount,2);
assert.equal(remote('set_step',{sceneId:look.sceneId,stepNumber:1,step:{hold:5}}).stepCount,2);
assert.equal(remote('get_scene',{sceneId:look.sceneId,stepNumber:1}).step.hold,5);
assert.throws(()=>remote('set_step',{sceneId:look.sceneId,stepNumber:1,step:{hold:0}}),/Ungültiger Step/);
assert.throws(()=>remote('set_step',{sceneId:look.sceneId,stepNumber:1,step:{fixtures:[{fixtureId:mover.id,channels:[{channel:11,value:10}]}]}}),/DMX-Kanalwert/);
assert.equal(remote('get_scene',{sceneId:look.sceneId,stepNumber:1}).step.hold,5);
assert.equal(JSON.parse(memory.get(run('storageKey'))).scenes.find(scene=>scene.id===look.sceneId).steps[0].hold,5);
run('selectProgrammingScene("moving-look"); setupDraft.hold=10;');
assert(run('universalChannelControls([data.lights.at(-1)]).includes("Pan fein")'));
assert.throws(()=>remote('set_step',{sceneId:look.sceneId,stepNumber:1,step:{hold:6}}),/ungespeicherte Änderungen/);
assert.equal(run('setupDraft.hold'),10);
const storage=context.localStorage;
context.localStorage={...storage,setItem(){throw Error('Storage unavailable');}};
assert.throws(()=>remote('set_step',{sceneId:look.sceneId,stepNumber:2,step:{hold:8}}),/nicht gespeichert/);
context.localStorage=storage;
assert.equal(remote('get_scene',{sceneId:look.sceneId,stepNumber:2}).step.hold,4);
const uking11='PAN,PAN_FINE,TILT,TILT_FINE,PAN_SPEED,D,S,R,G,B,W';
const uking13=uking11+',U,U';
const movingOptions=run('mappingFields({visualType:"moving",mapping:"",customMapping:true})');
assert(movingOptions.includes('U’King ZQ02040 · 11 Kanäle')&&movingOptions.includes('U’King ZQ02040 · 13 Kanäle'));
assert(movingOptions.includes('Eigene DMX-Kanalfolge'));
assert(!run('mappingFields({visualType:"par",mapping:"D"})').includes('ZQ02040'));
for(const [mapping,address] of [[uking11,120],[uking13,131]]){
 const fixture=remote('add_fixture',{name:'ZQ02040',type:'moving',mapping,address}).fixture;
 const step={values:{[fixture.id]:{color:'#123456',level:100,white:100,channels:{0:120,4:70}}}};
 const frame=run('encodeFrame('+JSON.stringify(step)+',"",100)');
 assert.deepEqual(Array.from(frame.slice(address-1,address-1+mapping.split(',').length)),
  [120,0,0,0,70,255,0,18,52,86,255,...(mapping===uking13?[0,0]:[])]);
}
console.log('Passed: MCP fixture and scene programming, Moving Head 16-bit pan/tilt, saved steps, live interlock, unsaved drafts and storage rollback.');
console.log('Passed: vertical 48-row scene list and matching Perform slot creation without duplicates.');
console.log('Passed: bank-filtered scene loading, draft preservation, scene creation in selected bank and one shared save form.');
console.log('Passed: centralized scene choice, dirty drafts, undo/redo including deleted fixtures and draft colors, step move/copy, atomic fixture batches, backup recovery/limits/live lock, scene labels and live status.');
`;
new Function('require','process',source)(require,process);
