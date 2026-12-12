import {Compartment, EditorState} from '@codemirror/state';
import {EditorView, keymap, lineNumbers, highlightActiveLine, highlightActiveLineGutter, drawSelection} from '@codemirror/view';
import {defaultKeymap, history, historyKeymap, indentWithTab, undo} from '@codemirror/commands';
import {StreamLanguage, syntaxHighlighting, HighlightStyle, bracketMatching, indentOnInput} from '@codemirror/language';
import {tags} from '@lezer/highlight';
import {autocompletion, completionKeymap, closeBrackets, closeBracketsKeymap} from '@codemirror/autocomplete';
import {searchKeymap, highlightSelectionMatches} from '@codemirror/search';
import {setDiagnostics} from '@codemirror/lint';
const $ = id => document.getElementById(id);
const legacyKeywords = ['reduce','function','injective','functions','injections','kinds','let','in','else','then','if','unless','converse','empty','assert','new','free','where','outside','tag','true','false'];
const nextKeywords = ['namespace','module','import','fresh','new','free','not','this','let','in','collect','from'];
let languageMode='next';
const keywordsForMode=()=>languageMode==='next'?nextKeywords:legacyKeywords;
const languageSlot=new Compartment();
const language = () => StreamLanguage.define({
  startState: () => ({comments:0}),
  token(stream,state) {
    if(state.comments){if(stream.match('/*'))state.comments++;else if(stream.match('*/'))state.comments--;else stream.next();return 'comment';}
    if(stream.eatSpace())return null;
    if(stream.match('#')){stream.skipToEnd();return 'comment';}
    
    if(stream.match(/"(?:[^"\\]|\\.)*(?:"|$)/))return 'string';
    if(stream.match(/\?[A-Za-z_][\w']*/))return 'variableName.special';
    if(stream.match(/-?\d+/))return 'number';
    if(stream.match(/[A-Za-z_][\w']*/))return keywordsForMode().includes(stream.current())?'keyword':'variableName';
    if(stream.match('...')||stream.match(/[@:$~']/)||stream.match('=>')||stream.match('==')||stream.match('!=')||stream.match('^'))return 'operator';stream.next();return null;
  },languageData:{commentTokens:{line:'#'}},
});
const theme=EditorView.theme({
  '&':{color:'#e4f0e7',backgroundColor:'#122c28'},
  '.cm-gutters':{color:'#78968a',backgroundColor:'#122c28',border:'none',paddingRight:'9px'},
  '.cm-activeLine, .cm-activeLineGutter':{backgroundColor:'#204038'},
  '.cm-cursor, .cm-dropCursor':{borderLeftColor:'#f4aa74'},
  '&.cm-focused .cm-selectionBackground, .cm-selectionBackground, ::selection':{backgroundColor:'#38624f'},
  '.cm-tooltip':{color:'#193d2a',backgroundColor:'#f6faf5',border:'1px solid #9ab09e'},
  '.cm-panels':{backgroundColor:'#edf4ed',color:'#183e2b'},'.cm-searchMatch':{backgroundColor:'#936f35'},
},{dark:true});
const highlight=HighlightStyle.define([{tag:tags.keyword,color:'#f4b885'},{tag:tags.string,color:'#c6e39a'},{tag:tags.number,color:'#afc9ee'},{tag:tags.comment,color:'#8ea99b',fontStyle:'italic'},{tag:tags.special(tags.variableName),color:'#c4b4ef'},{tag:tags.operator,color:'#91dbb9'}]);
let catalogs={},drafts={},examples=[],selected,worker,active=null,engineReady=false,nextId=0,saved=null,lastRequest=null;
const limitLabel=document.createElement('label');limitLabel.className='reduction-limit';limitLabel.textContent='Reduction budget ';
const limitInput=document.createElement('input');limitInput.type='number';limitInput.min='0';limitInput.max='2000000000';limitInput.step='1';limitInput.value='20000000';limitInput.setAttribute('aria-label','Cooperative reduction budget');limitLabel.append(limitInput);$('query-help').after(limitLabel);
const storageKey='exfol-playground-draft-v1';
try{saved=JSON.parse(localStorage.getItem(storageKey));drafts=JSON.parse(localStorage.getItem(storageKey+'-modes'))||{};if(saved&&!drafts.legacy)drafts.legacy=saved;}catch{/* Storage may be disabled. */}
const view=new EditorView({parent:$('editor'),state:EditorState.create({doc:'',extensions:[
  lineNumbers(),history(),drawSelection(),highlightActiveLine(),highlightActiveLineGutter(),EditorView.lineWrapping,
  languageSlot.of(language()),theme,syntaxHighlighting(highlight),bracketMatching(),indentOnInput(),closeBrackets(),highlightSelectionMatches(),
  autocompletion({override:[context=>{const word=context.matchBefore(/[\w']*/);if(!word||(word.from===word.to&&!context.explicit))return null;
    const names=[...view.state.doc.toString().matchAll(/\b([A-Za-z_][\w']*)\s*=/g)].map(m=>m[1]);
    return {from:word.from,options:[...new Set([...keywordsForMode(),...names])].map(label=>({label,type:keywordsForMode().includes(label)?'keyword':'variable'}))};}]}),
  keymap.of([{key:'Mod-Enter',run:()=>{run('inspect');return true;}},...closeBracketsKeymap,...defaultKeymap,...historyKeymap,...searchKeymap,...completionKeymap,indentWithTab]),
  EditorView.contentAttributes.of({'aria-label':'Exfol source code',spellcheck:'false',autocapitalize:'off',autocorrect:'off'}),
  EditorView.updateListener.of(update=>{if(update.docChanged){persist();markStale();}}),
]})});
function persist(){if(!selected)return;try{drafts[languageMode]={example:selected.id,source:view.state.doc.toString(),query:$('query').value};localStorage.setItem(storageKey+'-modes',JSON.stringify(drafts));}catch{$('save-note').textContent='Browser storage unavailable. Download your draft to keep it.';}}
function markStale(){$('stale').hidden=!lastRequest||(lastRequest.source===view.state.doc.toString()&&lastRequest.query===$('query').value&&lastRequest.reductionLimit===Number(limitInput.value));}
function enableControls(){$('run').disabled=!engineReady||!!active;$('check').disabled=!engineReady||!!active||languageMode==='next';$('cancel').hidden=!active;$('result-panel').setAttribute('aria-busy',active?'true':'false');}
function startWorker(){engineReady=false;enableControls();$('engine').textContent='Loading Haskell engine…';worker=new Worker('worker.js',{type:'module'});
  worker.onerror=event=>finishError(event.message||'Engine could not start. Reload to retry.');
  worker.onmessage=({data})=>{if(data.ready){engineReady=true;$('engine').textContent='Haskell → WebAssembly · local execution';enableControls();return;}
    if(data.fatal){finishError(data.fatal);return;}if(!active||data.id!==active.id)return;
    const request=active;clearTimeout(request.timer);active=null;enableControls();$('elapsed').textContent=`${Math.round(performance.now()-request.started)} ms`;
    lastRequest=request;markStale();render(data.error?{kind:'aborted',output:`${data.errorCode || 'host_error'}: ${data.error}`}:data.result);};
}
function finishError(message){if(active)clearTimeout(active.timer);active=null;engineReady=false;enableControls();$('engine').textContent='Engine unavailable';render({kind:'aborted',output:message});}
function cancel(message='Cancelled. No conclusion about the result was established.'){if(!active)return;clearTimeout(active.timer);worker.terminate();active=null;render({kind:'aborted',output:message});startWorker();}
function run(mode){if(!engineReady||active)return;if(languageMode==='next')mode='next-probe';view.dispatch(setDiagnostics(view.state,[]));
  const reductionLimit=Number(limitInput.value);if(!Number.isSafeInteger(reductionLimit)||reductionLimit<0||reductionLimit>2000000000){render({kind:'aborted',output:'Reduction budget must be an integer from 0 to 2,000,000,000.'});return;}
  const request={id:++nextId,mode,reductionLimit,query:$('query').value.trim(),source:view.state.doc.toString(),started:performance.now()};
  request.timer=setTimeout(()=>cancel('Stopped after 8 seconds. This playground limit proves neither success nor failure.'),8000);active=request;enableControls();
  $('status').textContent='Evaluating…';$('status').className='badge neutral';$('summary').textContent='Constructing relations and inspecting your expression.';$('elapsed').textContent='';
  worker.postMessage({id:request.id,mode,query:request.query,source:request.source,reductionLimit:request.reductionLimit,modules:selected?.modules||{}});
}
function node(tag,text,className){const element=document.createElement(tag);if(text!=null)element.textContent=text;if(className)element.className=className;return element;}
function card(title,text,style=''){const section=node('section',null,`result-card ${style}`);section.append(node('h3',title),node('pre',text));$('results').append(section);return section;}
function render(result){
  if(result.protocol==='exfol.probe'){renderNext(result);return;}
  if(matchMedia('(max-width:850px)').matches) $('result-panel').scrollIntoView({behavior:'smooth',block:'start'});
  const labels={constrained:'Constrained',complete:'Complete',failure:'Proved failure',incomplete:'Incomplete',error:'Diagnostic',checked:'Checked',aborted:'Stopped by host'};
  $('status').textContent=labels[result.kind]||'Unknown response';$('status').className=`badge ${result.kind}`;$('results').replaceChildren();$('output').textContent=result.output||'';$('raw').hidden=false;
  const summaries={constrained:`Outputs retain their joint restrictions. Existence of a satisfying assignment: ${result.existence}. This does not prove success for every input assignment.`,complete:'Every output is known. The values may themselves contain symbolic parameters.',failure:'The expression has no outputs. This is distinct from returning an empty relation.',incomplete:`Existence: ${result.existence}. Unresolved branches remain inspectable.`,checked:'The current definitions and assertions passed their required checks.',error:'The program or expression could not be accepted. No partial result is being accepted as a proof.',aborted:'No semantic conclusion was established. Try a smaller expression or run the native CLI.'};
  $('summary').textContent=summaries[result.kind]||'Unexpected engine response.';
  for(const value of result.values||[]){const section=card('Successful value',value.display);const details=node('details');details.append(node('summary','Inspect stored structure'),node('pre',value.structure));section.append(details);}
  for(const item of result.constrained||[]){const section=card('Constrained value',item.value.display);section.append(node('p',item.constraints,'context'));}
  if(typeof result.source==='string')card('Reusable expression',result.source);
  else (result.sources||[]).forEach((source,index)=>card(`Reusable alternative ${index+1}`,source));
  const pendingLines=(result.output||'').split('\n').map(line=>line.trimStart()).filter(line=>line.startsWith('pending: '));
  (result.residuals||[]).forEach((item,index)=>{const section=card('Unresolved computation',pendingLines[index]?.slice(9)||item.computation,'residual');section.append(node('p',item.context,'context'));const details=node('details');details.append(node('summary','Stopping diagnostics'),node('pre',item.diagnostics.join('\n')));section.append(details);});
  if(['error','aborted'].includes(result.kind)){const section=card(result.kind==='error'?'Diagnostic':'Host limit',result.output,'error-card');
    if(result.kind==='error'){const location=result.output.match(/playground\.exfol:(\d+):(\d+)/)||result.output.match(/"playground\.exfol" \(line (\d+), column (\d+)\)/);
      if(location&&lastRequest?.source===view.state.doc.toString()){const row=Math.min(Number(location[1]),view.state.doc.lines),line=view.state.doc.line(row),pos=Math.min(line.to,line.from+Number(location[2])-1);
        view.dispatch(setDiagnostics(view.state,[{from:pos,to:Math.min(line.to,pos+1),severity:'error',message:result.output}]));
        const jump=node('button',`Go to line ${row}`,'quiet');jump.onclick=()=>{view.dispatch({selection:{anchor:pos},effects:EditorView.scrollIntoView(pos)});view.focus();};section.append(jump);}}}
  if(result.kind==='failure')card('No outputs','∅');if(result.kind==='checked')card('Checks passed',result.output);
}
function renderNext(result){
  if(matchMedia('(max-width:850px)').matches)$('result-panel').scrollIntoView({behavior:'smooth',block:'start'});
  const labels={success:'Successful outputs',constrained:'Constrained solution space',partial:'Known outputs; computation incomplete',no_outputs:'No outputs',parse_error:'Parse diagnostic',input_error:'Input diagnostic',refused:'Evaluation refused',resource_stop:'Cooperative resource stop',implementation_error:'Implementation error',stopped:'Stopped computation'};
  $('status').textContent=labels[result.status]||'Unknown response';$('status').className='badge '+(['success','constrained'].includes(result.status)?'complete':'neutral');
  $('results').replaceChildren();$('raw').hidden=false;$('output').textContent=JSON.stringify(result,null,2);
  $('summary').textContent=result.status==='partial'?'Some outputs are known, but additional alternatives remain stopped. The full reusable computation retains both the known outputs and the unfinished work in one shared scope.':result.status==='stopped'?'Evaluation stopped before lookup success or failure could be established. The residual expression preserves the saved computation; it is not a successful value.':result.status==='constrained'?'Successful symbolic results. The reusable expression retains shared variables and their joint restrictions; this is not stopped evaluation.':result.status==='success'?'Pure next-version evaluation. Annotations are retained but not executed by this probe.':result.status==='no_outputs'?'No outputs were produced. This differs from returning the empty cloud.':'No conclusion of absence was established. The next implementation may lack a required capability.';
  for(const value of result.values||[])card(value.reconstruction==='available'?(result.status==='partial'?'Known output preview; alternatives incomplete':result.status==='constrained'?'Joint reusable expression':'Reusable expression'):'Successful value; reconstruction unavailable',value.source??value.message);
  if(result.residual)card(result.residual.reconstruction==='available'?(result.status==='partial'?'Reusable full computation':'Reusable stopped expression'):'Stopped expression; reconstruction unavailable',result.residual.source??result.residual.message);
  for(const diagnostic of result.diagnostics||[]){const section=card(`Diagnostic · ${diagnostic.code}`,diagnostic.message,'diagnostic-card');if(diagnostic.path?.length)section.append(node('p',diagnostic.path.join(' → '),'context'));if(diagnostic.variables?.length)section.append(node('p','Unresolved variables: '+diagnostic.variables.join(', '),'context'));if(diagnostic.obligations?.length)section.append(node('pre',diagnostic.obligations.join('\n')));}
  if(result.diagnostics_truncated)card('Diagnostic limit','Additional diagnostic entries or path frames were omitted.');
  if(result.message&&!(result.diagnostics||[]).length)card('Diagnostic',result.message,'error-card');
  if(result.status==='no_outputs')card('No outputs','∅');
}
function switchMode(mode){
  if(active)cancel('Language switched. No conclusion was established.');persist();languageMode=mode;examples=catalogs[mode];$('language-mode').value=mode;
  $('example').replaceChildren(...examples.map(example=>{const option=node('option',example.title);option.value=example.id;return option;}));
  limitLabel.hidden=mode!=='next';$('query-help').textContent=mode==='next'?'Explicit imports; relation(value) application; ...cloud precipitation. Pure probe only. Parity gaps can produce refusals.':'Original syntax: relation(value), then and else. Original solver backend.';
  view.dispatch({effects:languageSlot.reconfigure(language())});
  const draft=drafts[mode],initial=examples.find(example=>example.id===draft?.example)||examples[0];choose(initial,draft);
  lastRequest=null;markStale();$('results').replaceChildren();$('raw').hidden=true;$('output').textContent='';$('elapsed').textContent='';$('status').textContent='Ready';$('summary').textContent=mode==='next'?'Next syntax uses the actual next evaluator. This is a parity preview, not full prototype equivalence.':'Original prototype evaluator selected.';enableControls();
}
function choose(example,draft){selected=example;$('example').value=example.id;$('description').textContent=example.description;
  view.dispatch({changes:{from:0,to:view.state.doc.length,insert:draft?.source??example.source}});$('query').value=draft?.query??example.queries[0];
  $('queries').replaceChildren(...example.queries.map(query=>{const button=node('button',query);button.onclick=()=>{$('query').value=query;persist();markStale();};return button;}));
  view.dispatch(setDiagnostics(view.state,[]));persist();markStale();
}
$('example').onchange=()=>choose(examples.find(example=>example.id===$('example').value));$('reset').onclick=()=>choose(selected);
$('run').onclick=()=>run('inspect');$('check').onclick=()=>run('check');$('cancel').onclick=()=>cancel();
limitInput.oninput=()=>markStale();
$('query').oninput=()=>{persist();markStale();};$('query').onkeydown=event=>{if(event.key==='Enter'){event.preventDefault();run('inspect');}};
$('undo').onclick=()=>{undo(view);view.focus();};for(const button of document.querySelectorAll('[data-insert]'))button.onclick=()=>{view.dispatch(view.state.replaceSelection(button.dataset.insert));view.focus();};
$('download').onclick=()=>{const url=URL.createObjectURL(new Blob([view.state.doc.toString()],{type:'text/plain;charset=utf-8'}));const link=node('a');link.href=url;link.download='playground.exfol';link.click();setTimeout(()=>URL.revokeObjectURL(url),1000);};
$('language-mode').onchange=()=>switchMode($('language-mode').value);
try{const [legacy,next]=await Promise.all(['examples.json','next-examples.json'].map(async path=>(await fetch(path)).json()));catalogs={legacy,next};switchMode('next');startWorker();
}catch(error){finishError(`Could not initialize the playground: ${error.message}`);}
