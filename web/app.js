'use strict';
const $=id=>document.getElementById(id);
let selected,engine,busy=false,ready=false,generation=0,resultURL,resultFile,sourceURL,sourceDuration=0;
const ids=['format','mode','start','duration','quality','width','preset','threads','fps','denoise','audio','bitrate','custom','rotation','processing','brightness','contrast','gamma','saturation','crop','cropW','cropH','cropX','cropY','cropHorizontal','cropVertical','scaleMethod','denoiseStrength','temporalWindow','sharpen','deinterlace','look','channels','volume','normalize','sampleRate','audioFadeIn','audioFadeOut','codec','rateMode','videoBitrate','metadata'];
const mime={mp4:'video/mp4',webm:'video/webm',mp3:'audio/mpeg',wav:'audio/wav'};
function status(text){$('status').textContent=text;}
function log(text){$('log').textContent=($('log').textContent+'\n'+text).slice(-60000);$('log').scrollTop=$('log').scrollHeight;}
function tokens(text){
 const args=[];let word='',quote=null,escape=false,started=false;
 for(const ch of text){if(escape){word+=ch;escape=false;started=true;continue;}if(ch==='\\'&&quote!=="'"){escape=true;started=true;continue;}if(quote){if(ch===quote)quote=null;else word+=ch;continue;}if(ch==='"'||ch==="'"){quote=ch;started=true;continue;}if(/\s/.test(ch)){if(started){args.push(word);word='';started=false;}}else{word+=ch;started=true;}}
 if(quote||escape)throw Error('Close all quotes and remove trailing backslashes.');if(started)args.push(word);return args;
}
function show(args){return args.map(a=>/^[\w.:+?=/-]+$/.test(a)?a:"'"+a.replace(/'/g,"'\\''")+"'").join(' ');}
function num(id,min=0){const value=Number($(id).value);if(!Number.isFinite(value)||value<min)throw Error('Invalid value for '+id+'.');return value;}
function length(test=false){const duration=$('duration').value,start=num('start');let result=duration!==''?num('duration',.001):(sourceDuration?Math.max(0,sourceDuration-start):0);if(test)result=result?Math.min(result,10):10;return result;}
function audioFilters(test=false){
 const filters=[];if(num('volume',-24)!==0)filters.push(`volume=${$('volume').value}dB`);
 if($('normalize').value==='on')filters.push('loudnorm=I=-16:TP=-1.5:LRA=11');
 const fadeIn=num('audioFadeIn'),fadeOut=num('audioFadeOut');
 if(fadeIn)filters.push(`afade=t=in:st=0:d=${fadeIn}`);
 if(fadeOut){const duration=length(test);if(!duration)throw Error('Set duration for audio fade out, or load source metadata.');filters.push(`afade=t=out:st=${Math.max(0,duration-fadeOut)}:d=${fadeOut}`);}
 return filters;
}
function videoFilters(){
 const filters=[];if($('deinterlace').value==='on')filters.push('yadif');
 const crop=$('crop').value;
 if(crop==='custom'){
  const w=num('cropW',2),h=num('cropH',2),x=num('cropX'),y=num('cropY');if(w%2||h%2)throw Error('Use even custom crop dimensions.');filters.push(`crop=${w}:${h}:${x}:${y}`);
 }else if(crop!=='none'){
  const ratio=crop==='1'?'1':crop,w=`trunc(min(iw\\,ih*${ratio})/2)*2`,h=`trunc(min(ih\\,iw/(${ratio}))/2)*2`;
  filters.push(`crop=w=${w}:h=${h}:x=(iw-ow)*${num('cropHorizontal')/100}:y=(ih-oh)*${num('cropVertical')/100}`);
 }
 if($('rotation').value==='90')filters.push('transpose=1');if($('rotation').value==='270')filters.push('transpose=2');if($('rotation').value==='180')filters.push('hflip','vflip');
 if(['horizontal','both'].includes($('flip').value))filters.push('hflip');if(['vertical','both'].includes($('flip').value))filters.push('vflip');
 const strength=num('denoiseStrength',.1),denoise=$('denoise').value;
 if(denoise==='hqdn3d')filters.push(`hqdn3d=${strength}:${strength*.75}:${strength*1.5}:${strength*1.125}`);
 if(['nlmeans','combined'].includes(denoise))filters.push(`nlmeans=s=${strength}:p=7:r=15`);
 if(['temporal','combined'].includes(denoise))filters.push(`atadenoise=s=${$('temporalWindow').value}`);
 if(Number($('brightness').value)!==0||['contrast','gamma','saturation'].some(id=>Number($(id).value)!==1))filters.push(`eq=brightness=${$('brightness').value}:contrast=${$('contrast').value}:gamma=${$('gamma').value}:saturation=${$('saturation').value}`);
 if($('look').value==='mono')filters.push('hue=s=0');if($('look').value==='warm')filters.push('colorbalance=rs=.04:bs=-.04');if($('look').value==='cool')filters.push('colorbalance=rs=-.04:bs=.04');
 filters.push($('width').value==='original'?'scale=trunc(iw/2)*2:trunc(ih/2)*2':`scale=${$('width').value}:-2:flags=${$('scaleMethod').value}`);
 if(num('sharpen'))filters.push(`unsharp=5:5:${$('sharpen').value}:5:5:0`);
 return filters;
}
function visualArgs(test=false){
 const format=$('format').value,video=['mp4','webm'].includes(format),copy=$('processing').value==='copy';
 if(copy){if(!video)throw Error('Stream copy is available for MP4 and WebM containers.');return ['-map','0:v:0?','-map','0:a:0?','-c','copy',...($('metadata').value==='strip'?['-map_metadata','-1']:[])];}
 const args=[];
 if(video){
  args.push('-map','0:v:0');if($('audio').value!=='mute')args.push('-map','0:a:0?');
  args.push('-vf',videoFilters().join(','));if($('fps').value!=='original')args.push('-r',$('fps').value);
  if(format==='mp4'){
   args.push('-c:v',$('codec').value,'-preset',$('preset').value,'-pix_fmt','yuv420p','-movflags','+faststart');
   if($('rateMode').value==='crf')args.push('-crf',$('quality').value);else args.push('-b:v',num('videoBitrate',50)+'k');
   if($('codec').value==='libx265')args.push('-tag:v','hvc1');
  }else{
   args.push('-c:v','libvpx','-deadline','realtime','-cpu-used','8','-b:v',num('videoBitrate',50)+'k');if($('rateMode').value==='crf')args.push('-crf',$('quality').value);
  }
  if($('threads').value!=='0')args.push('-threads',$('threads').value);
 }else args.push('-vn');
 if(video&&$('audio').value==='mute')args.push('-an');
 else if(video&&$('audio').value==='copy')args.push('-c:a','copy');
 else{
  const codec=format==='mp3'?'libmp3lame':format==='wav'?'pcm_s16le':format==='webm'?'libvorbis':'aac';args.push('-c:a',codec);
  if(format!=='wav')args.push('-b:a',$('bitrate').value+'k');
  const filters=audioFilters(test);if(filters.length)args.push('-af',filters.join(','));
  if($('channels').value!=='original')args.push('-ac',$('channels').value);
  if($('sampleRate').value!=='original')args.push('-ar',$('sampleRate').value);
 }
 if($('metadata').value==='strip')args.push('-map_metadata','-1');return args;
}
function paths(){const ext=selected?.name.split('.').pop().replace(/[^a-z0-9]/gi,'').slice(0,12)||'mov';return {input:'input.'+ext,output:'output.'+$('format').value};}
function command(test=false){
 const {input,output}=paths(),args=['-y'],start=num('start'),duration=$('duration').value;
 if(sourceDuration&&start>=sourceDuration)throw Error('Trim start is past the end of the source.');
 if(start)args.push('-ss',String(start));args.push('-i',input);
 if(test||duration!=='')args.push('-t',String(length(test)));
 const outputArgs=$('mode').value==='custom'?tokens($('custom').value):visualArgs(test);
 if(!outputArgs.length)throw Error('Enter output arguments or copy the visual settings.');
 if(outputArgs.some(a=>['ffmpeg','-i','-y','-n'].includes(a)))throw Error('Use output options only; the app supplies input and filenames.');
 args.push(...outputArgs,output);return args;
}
ids.push('flip','target');
function nativeCommand(test=false){
 const sourceName=$('nativeFilename').value.trim()||selected?.name;if(!sourceName)throw Error('Choose a source or enter its a-Shell filename.');
 if($('mode').value==='custom')throw Error('Use visual mode for the native command generator. Custom arguments may target a different build.');
 if($('processing').value!=='copy'&&$('denoise').value==='hqdn3d')throw Error('Your native build lacks HQDN3D. Choose NLMeans, temporal, combined, or off.');
 const start=num('start'),args=['-y'];if(start)args.push('-ss',String(start));args.push('-i',sourceName);if(test||$('duration').value!=='')args.push('-t',String(length(test)));
 if($('processing').value==='copy')args.push('-map','0:v:0?','-map','0:a:0?','-c','copy');
 else{
 args.push('-map','0:v:0');if($('audio').value!=='mute')args.push('-map','0:a:0?');args.push('-vf',videoFilters().join(','));if($('fps').value!=='original')args.push('-r',$('fps').value);
 const hevc=$('target').value==='native-hevc';args.push('-c:v',hevc?'hevc_videotoolbox':'h264_videotoolbox','-b:v',num('videoBitrate',50)+'k','-pix_fmt','yuv420p');if(hevc)args.push('-tag:v','hvc1');
 if($('audio').value==='mute')args.push('-an');else if($('audio').value==='copy')args.push('-c:a','copy');else{args.push('-c:a','aac','-b:a',$('bitrate').value+'k');const filters=audioFilters(test);if(filters.length)args.push('-af',filters.join(','));if($('channels').value!=='original')args.push('-ac',$('channels').value);if($('sampleRate').value!=='original')args.push('-ar',$('sampleRate').value);}
 }
 if($('metadata').value==='strip')args.push('-map_metadata','-1');
 const name=($('outputName').value.trim()||sourceName.split('/').pop().replace(/\.[^.]+$/,'')+'-cleaned').replace(/\.(mp4|webm|mp3|wav)$/i,'')+(test?'-test':'')+'.mp4';
 if(name===sourceName)throw Error('Choose an output name different from the source.');args.push('-movflags','+faststart',name);return args;
}
function nativeShellCommand(test=false){
 const args=nativeCommand(test),directory=$('nativeDirectory').value.trim();let prefix='';
 if($('nativeLocationMode').value==='bookmark'){const bookmark=$('nativeBookmark').value.trim();if(!bookmark)throw Error('Enter the a-Shell bookmark name.');prefix='jump '+show([bookmark])+' && ';}
 else if(directory){let path;if(directory==='~')path='"$HOME"';else if(directory.startsWith('~/'))path='"$HOME"/'+show([directory.slice(2)]);else path=show([directory]);prefix='cd '+path+' && ';}
 return prefix+'ffmpeg '+show(args);
}
function commandText(){return $('target').value==='browser'?'ffmpeg '+show(command()):nativeShellCommand();}
function encodeURL(value){return encodeURIComponent(value).replace(/[!'()*]/g,c=>'%'+c.charCodeAt(0).toString(16).toUpperCase());}
function handoffLinks(command){const scheme=$('shellScheme').value;if(!['ashell','ashellmini'].includes(scheme))throw Error('Choose an a-Shell edition.');return {shell:scheme+'://'+encodeURL(command),shortcut:'shortcuts://run-shortcut?name='+encodeURL($('shortcutName').value.trim()||'Local Cut Export')+'&input=text&text='+encodeURL(command)};}
function activeCommand(test=false){return $('target').value==='browser'?command(test):nativeCommand(test);}
const videoIds=['quality','width','preset','threads','fps','denoise','rotation','brightness','contrast','gamma','saturation','crop','cropW','cropH','cropX','cropY','cropHorizontal','cropVertical','scaleMethod','denoiseStrength','temporalWindow','sharpen','deinterlace','look','flip','codec','rateMode','videoBitrate'];
const audioIds=['bitrate','channels','volume','normalize','sampleRate','audioFadeIn','audioFadeOut'];
function refresh(){
 const native=$('target').value!=='browser';
 $('nativeHint').hidden=!native;$('brokerPanel').hidden=!native;$('bookmarkLabel').hidden=$('nativeLocationMode').value!=='bookmark';$('nativeDirectory').disabled=$('nativeLocationMode').value==='bookmark';$('nativeCopy').hidden=!native;
 $('convert').hidden=native;$('test').hidden=native;$('inspectEngine').disabled=busy||!ready;
 const custom=$('mode').value==='custom',video=native||['mp4','webm'].includes($('format').value),copy=$('processing').value==='copy';
 $('customPanel').hidden=!custom;$('cropCustom').hidden=$('crop').value!=='custom';
 for(const id of ids)$(id).disabled=busy||(custom&&!['mode','custom','format','start','duration'].includes(id));
 for(const id of videoIds)$(id).disabled=busy||custom||copy||!video;
 for(const id of audioIds)$(id).disabled=busy||custom||copy||(video&&$('audio').value!=='encode');
 $('audio').disabled=busy||custom||copy||!video;
 $('codec').disabled=busy||custom||copy||$('format').value!=='mp4';$('preset').disabled=$('codec').disabled;
 $('quality').disabled=busy||custom||copy||!video||$('rateMode').value!=='crf';
 for(const node of document.querySelectorAll('input[type=range][id]')){const output=$(node.id+'Value');if(output)output.textContent=node.value;}
 const warnings=[];if(copy)warnings.push('Stream copy bypasses filters and encoding controls; codec/container compatibility is required. Cuts may land on keyframes.');
 if(custom)warnings.push('Custom mode overrides visual processing settings; trim and output format remain active.');
 if(selected?.size>200*1048576)warnings.push('Large source: browser memory may be insufficient. Start with a test; even a trim loads the whole source file.');
 if(!custom&&$('codec').value==='libx265'&&video&&!copy)warnings.push('x265 uses software encoding and may be slow on iPhone.');
 if(!custom&&$('denoise').value==='combined'&&!copy)warnings.push('Combined cleanup can be slow. Inspect moving faces for trails.');
 $('warnings').hidden=!warnings.length;$('warnings').textContent=warnings.join('\n');
 $('convert').textContent=['mp3','wav'].includes($('format').value)?'Export audio':'Export video';
 if(native){for(const id of ['format','codec','quality','preset','threads','rateMode'])$(id).disabled=true;$('videoBitrate').disabled=busy||copy;warnings.push('a-Shell target: MP4 hardware encoding uses target bitrate; browser codec, CRF, speed and thread settings do not apply.');$('warnings').hidden=false;$('warnings').textContent=warnings.join('\n');}
 try{$('command').textContent=commandText();if(native){const links=handoffLinks(nativeShellCommand());$('launchShell').href=links.shell;$('launchShortcut').href=links.shortcut;$('launchShell').removeAttribute('aria-disabled');$('launchShortcut').removeAttribute('aria-disabled');}}catch(error){$('command').textContent=error.message;for(const id of ['launchShell','launchShortcut']){$(id).removeAttribute('href');$(id).setAttribute('aria-disabled','true');}}
}
function controls(){for(const node of document.querySelectorAll('form button,#reset,#file'))node.disabled=busy;$('convert').disabled=busy||!ready||!selected;$('test').disabled=busy||!ready||!selected;$('cancel').disabled=false;$('cancel').hidden=!busy;refresh();}
for(const id of ids)$(id).addEventListener('input',()=>{if(id==='target'&&$('target').value!=='browser'){$('format').value='mp4';$('mode').value='visual';}$('quickPreset').value='manual';refresh();});
$('reset').addEventListener('click',()=>{$('form').reset();$('custom').value=show(visualArgs());refresh();});
$('copyVisual').addEventListener('click',()=>{try{$('custom').value=show(visualArgs());refresh();}catch(error){status(error.message);}});
$('copyCommand').addEventListener('click',async()=>{try{await navigator.clipboard.writeText(commandText());status('Command copied.');}catch{status('Could not copy. Select the command text manually.');}});
const presetValues={balanced:{format:'mp4',codec:'libx264',quality:'23',preset:'veryfast'},small:{format:'mp4',quality:'28',preset:'veryfast',width:'1280'},lowlight:{format:'mp4',denoise:'combined',denoiseStrength:'2',temporalWindow:'5',quality:'21'},landscape:{crop:'16/9',cropHorizontal:'50',cropVertical:'50'},audioOnly:{format:'mp3',bitrate:'192'}};
$('quickPreset').addEventListener('change',()=>{const name=$('quickPreset').value;if(!presetValues[name])return;const start=$('start').value,duration=$('duration').value;$('form').reset();$('start').value=start;$('duration').value=duration;for(const [id,value]of Object.entries(presetValues[name]))$(id).value=value;$('quickPreset').value=name;refresh();});
$('saveSettings').addEventListener('click',()=>{try{localStorage.setItem('local-cut-settings-v1',JSON.stringify(Object.fromEntries(ids.map(id=>[id,$(id).value]))));status('Settings saved in this browser.');}catch{status('Browser storage is unavailable. Copy the command to save it.');}});
$('loadSettings').addEventListener('click',()=>{try{const values=JSON.parse(localStorage.getItem('local-cut-settings-v1'));if(!values)throw Error();for(const id of ids){if(typeof values[id]!=='string')continue;const node=$(id);if(node.tagName==='SELECT'&&![...node.options].some(o=>o.value===values[id]))continue;node.value=values[id];}$('quickPreset').value='manual';refresh();status('Saved settings loaded.');}catch{status('No readable saved settings found.');}});
function time(seconds){return `${Math.floor(seconds/60)}:${String(Math.floor(seconds%60)).padStart(2,'0')}`;}
function choose(file){if(busy||!file)return;selected=file;sourceDuration=0;if(sourceURL)URL.revokeObjectURL(sourceURL);sourceURL=URL.createObjectURL(file);$('sourcePreview').src=sourceURL;$('sourceBox').hidden=false;$('sourceInfo').textContent='Reading source metadata…';$('fileInfo').textContent=file.name+' · '+(file.size/1048576).toFixed(1)+' MB';controls();}
$('file').addEventListener('change',event=>choose(event.target.files[0]));
for(const event of ['dragenter','dragover'])$('drop').addEventListener(event,e=>{e.preventDefault();$('drop').classList.add('drag');});
$('drop').addEventListener('dragleave',()=>$('drop').classList.remove('drag'));
$('drop').addEventListener('drop',event=>{event.preventDefault();$('drop').classList.remove('drag');choose(event.dataTransfer.files[0]);});
$('sourcePreview').addEventListener('loadedmetadata',()=>{const video=$('sourcePreview');sourceDuration=Number.isFinite(video.duration)?video.duration:0;$('scrub').max=sourceDuration||100;$('sourceInfo').textContent=`${video.videoWidth?video.videoWidth+' × '+video.videoHeight+' · ':''}${time(sourceDuration)} · source preview (unfiltered)`;refresh();});
$('sourcePreview').addEventListener('error',()=>{$('sourceInfo').textContent='Safari cannot preview this source. FFmpeg may still be able to process it.';});
$('sourcePreview').addEventListener('timeupdate',()=>{$('scrub').value=$('sourcePreview').currentTime;$('playheadValue').textContent=time($('sourcePreview').currentTime);});
$('scrub').addEventListener('input',()=>{$('sourcePreview').currentTime=Number($('scrub').value);});
$('markIn').addEventListener('click',()=>{$('start').value=$('sourcePreview').currentTime.toFixed(1);refresh();});
$('markOut').addEventListener('click',()=>{const duration=$('sourcePreview').currentTime-num('start');if(duration<=0){status('Move the playhead after the trim start.');return;}$('duration').value=duration.toFixed(1);refresh();});
$('cancel').addEventListener('click',()=>{generation++;try{engine?.exit();}catch{}engine=null;busy=false;$('progress').hidden=true;status('Cancelled. You can start another conversion.');controls();});
async function render(test=false){
 if(!ready||busy||!selected)return;
 let args;try{args=command(test);}catch(error){status(error.message);return;}
 const {input,output}=paths(),source=selected,format=$('format').value,token=++generation;
 const filename=($('outputName').value.trim()||source.name.replace(/\.[^.]+$/,'')+'-converted').replace(/[\\/:*?"<>|]/g,'-').replace(/\.(mp4|webm|mp3|wav)$/i,'')+(test?'-test':'')+'.'+format;
 let instance;busy=true;controls();$('sourcePreview').pause();$('resultPreview').pause();$('resultPreview').removeAttribute('src');$('resultPreview').load();if(resultURL)URL.revokeObjectURL(resultURL);resultFile=null;$('result').hidden=true;$('progress').hidden=false;$('progress').removeAttribute('value');$('log').textContent='';const began=performance.now();
 try{
  status('Loading FFmpeg…');if(!engine)engine=FFmpeg.createFFmpeg({corePath:new URL('vendor/ffmpeg-core.js',location.href).href,wasmPath:new URL('vendor/ffmpeg-core.wasm',location.href).href,workerPath:new URL('vendor/ffmpeg-core.worker.js',location.href).href,log:false});
  instance=engine;instance.setLogger(({message})=>{if(token===generation)log(message);});instance.setProgress(({ratio})=>{if(token===generation&&Number.isFinite(ratio)&&ratio>=0)$('progress').value=Math.min(.99,ratio);});
  if(!instance.isLoaded())await instance.load();if(token!==generation)return;
  status('Reading source…');const data=await FFmpeg.fetchFile(source);if(token!==generation)return;instance.FS('writeFile',input,data);
  log('ffmpeg '+show(args));status(test?'Rendering test… Keep this page open.':'Exporting… Keep this page open.');await instance.run(...args);if(token!==generation)return;
  const bytes=instance.FS('readFile',output);if(!bytes.byteLength)throw Error('Empty output. Check the log.');
  resultFile=new File([bytes],filename,{type:mime[format]});resultURL=URL.createObjectURL(resultFile);$('resultPreview').src=resultURL;
  $('download').href=resultURL;$('download').download=filename;$('resultInfo').textContent=(bytes.byteLength/1048576).toFixed(2)+' MB · '+((performance.now()-began)/1000).toFixed(1)+'s elapsed';$('result').hidden=false;
  $('share').hidden=!(navigator.canShare&&navigator.canShare({files:[resultFile]}));$('progress').value=1;status(test?'Test ready. Compare it with the source before exporting the full recording.':'Complete. Save your result below.');
 }catch(error){if(token===generation){status('Conversion failed: '+(error.message||String(error))+'. See engine log. Try a shorter clip or simpler filter chain.');try{instance?.exit();}catch{}engine=null;}}
 finally{if(token===generation){for(const path of [input,output])try{instance?.FS('unlink',path);}catch{}busy=false;controls();}}
}
$('form').addEventListener('submit',event=>{event.preventDefault();render();});$('test').addEventListener('click',()=>render(true));
$('share').addEventListener('click',async()=>{if(!resultFile)return;try{await navigator.share({files:[resultFile],title:'Converted media'});}catch(error){if(error.name!=='AbortError')status('Sharing unavailable. Use Download result.');}});
async function setup(){try{
 if(!window.FFmpeg?.createFFmpeg)throw Error('Missing FFmpeg assets. Run python3 scripts/fetch_assets.py, then reload.');
 if(!isSecureContext||!crossOriginIsolated||typeof SharedArrayBuffer==='undefined')throw Error('Threaded FFmpeg needs cross-origin isolation. Use the included server at localhost or its HTTPS forwarded port in a full browser tab.');
 for(const name of ['ffmpeg-core.js','ffmpeg-core.wasm','ffmpeg-core.worker.js']){const response=await fetch('vendor/'+name,{method:'HEAD'});if(!response.ok)throw Error('Missing '+name+'. Run the asset download script.');}
 ready=true;$('engineBadge').textContent='Engine files ready';status('Local engine available. Choose a recording.');
}catch(error){$('engineBadge').textContent='Setup needed';status(error.message);}controls();}
for(const id of ['outputName','nativeDirectory','nativeFilename','shellScheme','shortcutName','nativeLocationMode','nativeBookmark'])$(id).addEventListener('input',refresh);
$('nativeCopy').addEventListener('click',async()=>{try{await navigator.clipboard.writeText(nativeShellCommand());status('Command copied. Open a-Shell in the source folder and paste it.');}catch(error){status(error.message||'Copy unavailable. Select the command manually.');}});
$('inspectEngine').addEventListener('click',async()=>{if(busy||!ready)return;const token=++generation;busy=true;controls();$('log').textContent='';try{if(!engine)engine=FFmpeg.createFFmpeg({corePath:new URL('vendor/ffmpeg-core.js',location.href).href,wasmPath:new URL('vendor/ffmpeg-core.wasm',location.href).href,workerPath:new URL('vendor/ffmpeg-core.worker.js',location.href).href,log:false});engine.setLogger(({message})=>log(message));const instance=engine;if(!instance.isLoaded())await instance.load();if(token!==generation)return;await instance.run('-hide_banner','-filters');if(token!==generation)return;await instance.run('-hide_banner','-encoders');if(token===generation)status('Engine capabilities listed in the log.');}catch(error){if(token!==generation)return;status('Inspection failed: '+error.message);try{engine?.exit();}catch{}engine=null;}finally{if(token===generation){busy=false;controls();}}});
$('custom').value=show(visualArgs());setup();
