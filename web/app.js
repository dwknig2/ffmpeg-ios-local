'use strict';
const $=id=>document.getElementById(id);
let selected,engine,busy=false,ready=false,generation=0,resultURL,resultFile;
const ids=['format','mode','start','duration','quality','width','preset','threads','fps','denoise','audio','bitrate','custom','rotation','processing','brightness','contrast','gamma','saturation'];
const mime={mp4:'video/mp4',webm:'video/webm',mp3:'audio/mpeg',wav:'audio/wav'};
function status(text){$('status').textContent=text;}
function log(text){$('log').textContent=($('log').textContent+'\n'+text).slice(-20000);$('log').scrollTop=$('log').scrollHeight;}
function tokens(text){
 const args=[];let word='',quote=null,escape=false,started=false;
 for(const ch of text){if(escape){word+=ch;escape=false;started=true;continue;}if(ch==='\\'&&quote!=="'"){escape=true;started=true;continue;}if(quote){if(ch===quote)quote=null;else word+=ch;continue;}if(ch==='"'||ch==="'"){quote=ch;started=true;continue;}if(/\s/.test(ch)){if(started){args.push(word);word='';started=false;}}else{word+=ch;started=true;}}
 if(quote||escape)throw Error('Close all quotes and remove trailing backslashes.');if(started)args.push(word);return args;
}
function show(args){return args.map(a=>/^[\w.:+?=/-]+$/.test(a)?a:"'"+a.replace(/'/g,"'\\''")+"'").join(' ');}
function visualArgs(){
 const format=$('format').value,bitrate=$('bitrate').value+'k';
 if(format==='mp3')return ['-vn','-c:a','libmp3lame','-b:a',bitrate];
 if(format==='wav')return ['-vn','-c:a','pcm_s16le'];
 if($('processing').value==='copy')return ['-map','0:v:0?','-map','0:a:0?','-c','copy'];
 const args=['-map','0:v:0'];if($('audio').value!=='mute')args.push('-map','0:a:0?');
 const filters=[$('width').value==='original'?'scale=trunc(iw/2)*2:trunc(ih/2)*2':`scale=${$('width').value}:-2`];
 if($('denoise').value!=='none')filters.push($('denoise').value==='mild'?'hqdn3d=2:1.5:3:2.25':'hqdn3d=3:2:4:3');
 if($('rotation').value==='90')filters.push('transpose=1');if($('rotation').value==='270')filters.push('transpose=2');if($('rotation').value==='180')filters.push('hflip','vflip');
 if(Number($('brightness').value)!==0||['contrast','gamma','saturation'].some(id=>Number($(id).value)!==1))filters.push(`eq=brightness=${$('brightness').value}:contrast=${$('contrast').value}:gamma=${$('gamma').value}:saturation=${$('saturation').value}`);
 args.push('-vf',filters.join(','));if($('fps').value!=='original')args.push('-r',$('fps').value);
 if(format==='mp4')args.push('-c:v','libx264','-preset',$('preset').value,'-crf',$('quality').value,'-pix_fmt','yuv420p','-movflags','+faststart');
 else args.push('-c:v','libvpx','-deadline','realtime','-cpu-used','8','-crf',$('quality').value,'-b:v','1M');
 if($('threads').value!=='0')args.push('-threads',$('threads').value);
 if($('audio').value==='mute')args.push('-an');else if($('audio').value==='copy')args.push('-c:a','copy');else args.push('-c:a',format==='mp4'?'aac':'libvorbis','-b:a',bitrate);
 return args;
}
function paths(){const ext=selected?.name.split('.').pop().replace(/[^a-z0-9]/gi,'').slice(0,12)||'mov';return {input:'input.'+ext,output:'output.'+$('format').value};}
function command(){
 const {input,output}=paths(),args=['-y'],start=Number($('start').value||0),duration=$('duration').value;
 if(!Number.isFinite(start)||start<0||(duration!==''&&(!Number.isFinite(Number(duration))||Number(duration)<=0)))throw Error('Use a nonnegative start and positive duration.');
 if(start)args.push('-ss',String(start));args.push('-i',input);if(duration!=='')args.push('-t',String(Number(duration)));
 const outputArgs=$('mode').value==='custom'?tokens($('custom').value):visualArgs();
 if(!outputArgs.length)throw Error('Enter output options or copy the visual settings.');
 if(outputArgs.some(a=>['ffmpeg','-i','-y','-n'].includes(a)))throw Error('Use output options only; the app supplies the input and filenames.');
 args.push(...outputArgs,output);return args;
}
function refresh(){
 const custom=$('mode').value==='custom',video=['mp4','webm'].includes($('format').value);
 $('visual').hidden=custom;$('customPanel').hidden=!custom;$('video').hidden=!video;
 $('bitrateLabel').hidden=$('format').value==='wav'||(video&&$('audio').value!=='encode');
 for(const id of ['brightness','contrast','gamma','saturation'])$(id+'Value').textContent=$(id).value;
 const copy=!custom&&video&&$('processing').value==='copy';
 for(const id of ['quality','width','preset','threads','fps','denoise','rotation','audio','brightness','contrast','gamma','saturation'])$(id).disabled=busy||copy;
 $('qualityValue').textContent=$('quality').value;$('bitrateValue').textContent=$('bitrate').value;
 $('preset').disabled=busy||copy||$('format').value!=='mp4';
 try{$('command').textContent='ffmpeg '+show(command());}catch(error){$('command').textContent=error.message;}
}
function controls(){for(const node of document.querySelectorAll('form input,form select,form textarea,#copyVisual,#reset'))node.disabled=busy;$('file').disabled=busy;$('convert').disabled=busy||!ready||!selected;$('cancel').hidden=!busy;refresh();}
for(const id of ids)$(id).addEventListener('input',refresh);
$('reset').addEventListener('click',()=>{$('form').reset();$('custom').value=show(visualArgs());refresh();});
$('copyVisual').addEventListener('click',()=>{$('custom').value=show(visualArgs());refresh();});
$('file').addEventListener('change',event=>{selected=event.target.files[0];$('fileInfo').textContent=selected?selected.name+' · '+(selected.size/1048576).toFixed(1)+' MB':'No file selected.';controls();});
$('cancel').addEventListener('click',()=>{generation++;try{engine?.exit();}catch{}engine=null;busy=false;$('progress').hidden=true;status('Cancelled. You can start another conversion.');controls();});
$('form').addEventListener('submit',async event=>{
 event.preventDefault();if(!ready||busy||!selected)return;
 let args;try{args=command();}catch(error){status(error.message);return;}
 const {input,output}=paths(),source=selected,format=$('format').value,token=++generation;let instance;
 busy=true;controls();if(resultURL)URL.revokeObjectURL(resultURL);resultFile=null;$('result').hidden=true;$('progress').hidden=false;$('progress').removeAttribute('value');$('log').textContent='';
 try{
  status('Loading FFmpeg…');
  if(!engine)engine=FFmpeg.createFFmpeg({corePath:new URL('vendor/ffmpeg-core.js',location.href).href,wasmPath:new URL('vendor/ffmpeg-core.wasm',location.href).href,workerPath:new URL('vendor/ffmpeg-core.worker.js',location.href).href,log:false});
  instance=engine;instance.setLogger(({message})=>{if(token===generation)log(message);});instance.setProgress(({ratio})=>{if(token===generation&&Number.isFinite(ratio)&&ratio>=0)$('progress').value=Math.min(.99,ratio);});
  if(!instance.isLoaded())await instance.load();if(token!==generation)return;
  status('Reading source…');const data=await FFmpeg.fetchFile(source);if(token!==generation)return;instance.FS('writeFile',input,data);
  log('ffmpeg '+show(args));status('Converting… Keep this page open.');await instance.run(...args);if(token!==generation)return;
  const bytes=instance.FS('readFile',output);if(!bytes.byteLength)throw Error('Empty output. Check the log.');
  const name=(source.name.replace(/\.[^.]+$/,'')||'media')+'-converted.'+format;
  resultFile=new File([bytes],name,{type:mime[format]});resultURL=URL.createObjectURL(resultFile);
  $('download').href=resultURL;$('download').download=name;$('resultInfo').textContent=name+' · '+(bytes.byteLength/1048576).toFixed(2)+' MB';$('result').hidden=false;
  $('share').hidden=!(navigator.canShare&&navigator.canShare({files:[resultFile]}));$('progress').value=1;status('Complete. Save your result below.');
 }catch(error){if(token===generation){status('Conversion failed: '+(error.message||String(error))+' Check the log.');try{instance?.exit();}catch{}engine=null;}}
 finally{if(token===generation){for(const path of [input,output])try{instance?.FS('unlink',path);}catch{}busy=false;controls();}}
});
$('share').addEventListener('click',async()=>{if(!resultFile)return;try{await navigator.share({files:[resultFile],title:'Converted media'});}catch(error){if(error.name!=='AbortError')status('Sharing unavailable. Use Download result.');}});
async function setup(){try{
 if(!window.FFmpeg?.createFFmpeg)throw Error('Missing FFmpeg assets. Run python3 scripts/fetch_assets.py, then reload.');
 if(!isSecureContext||!crossOriginIsolated||typeof SharedArrayBuffer==='undefined')throw Error('Threaded FFmpeg needs cross-origin isolation. Use the included server at localhost or its HTTPS forwarded port, opened in a full browser tab.');
 for(const name of ['ffmpeg-core.js','ffmpeg-core.wasm','ffmpeg-core.worker.js']){const response=await fetch('vendor/'+name,{method:'HEAD'});if(!response.ok)throw Error('Missing '+name+'. Run the asset download script.');}
 ready=true;status('Local engine available. Choose a file.');
}catch(error){status(error.message);}controls();}
$('custom').value=show(visualArgs());setup();
