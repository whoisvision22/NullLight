const fs=require('fs');const harness=fs.readFileSync('tests/workspace.cjs','utf8').split('// Tests below')[0];const checks=String.raw`
return (async()=>{
 let resolveCapture,stops=0,closes=0,disconnects=0;
 const stream={getTracks:()=>[{stop(){stops++},addEventListener(){}}]};
 context.navigator={mediaDevices:{getUserMedia:()=>new Promise(resolve=>{resolveCapture=resolve}),enumerateDevices:async()=>[{kind:'audioinput',deviceId:'test',label:'Test Audio'}]}};
 context.window.AudioContext=function(){return {state:'running',currentTime:0,sampleRate:48000,resume:async()=>{},close:async()=>{closes++},createMediaStreamSource:()=>({connect(){},disconnect(){disconnects++}}),createAnalyser:()=>({fftSize:1024,frequencyBinCount:512})};};
 const pending=run('startMicrophone()');assert.equal(run('micState.busy'),true);run('stopMicrophone()');resolveCapture(stream);await pending;assert.equal(stops,1);assert.equal(run('micState.running'),false);
 context.navigator.mediaDevices.getUserMedia=async()=>stream;await run('startMicrophone()');assert.equal(run('micState.running'),true);assert.equal(run('micState.follow'),false);assert.equal(run('micState.devices.length'),1);run('stopMicrophone()');assert.equal(stops,2);assert.equal(closes,1);assert.equal(disconnects,1);
 context.navigator.mediaDevices.getUserMedia=async()=>{const e=new Error('denied');e.name='NotAllowedError';throw e};await run('startMicrophone()');assert.equal(run('micState.running'),false);assert.equal(run('micState.busy'),false);assert(run('micState.message').includes('nicht erlaubt'));
 console.log('Passed: microphone opt-in, cancellation before permission resolves, complete stream/context cleanup and permission denial handling.');
})();
`;new Function('require','process',harness+checks)(require,process).catch(e=>{console.error(e);process.exitCode=1;});
