const send = v => window.webkit.messageHandlers.pty.postMessage(v)
const term = new Terminal({cursorBlink:true,fontSize:12,fontFamily:'Menlo, monospace',scrollback:6000,lineHeight:1.17,theme:{background:'#17191d',foreground:'#e6e8eb',cursor:'#80d9b8',green:'#77c896',blue:'#78afff',red:'#fc827d'}})
const fit = new FitAddon.FitAddon()
term.loadAddon(fit)
const box=document.querySelector('#screen')
term.open(box)
term.onData(data=>send({data}))
term.onResize(({cols,rows})=>send({cols,rows}))
term.attachCustomKeyEventHandler(e=>{
 if(e.type==='keydown' && e.metaKey && e.key==='c' && term.hasSelection()){send({copy:term.getSelection()});return false}
 if(e.metaKey && e.key==='v')return false
 if(e.metaKey && e.key==='k'){term.clear();return false}
 return true
})
window.putChunk=s=>term.write(Uint8Array.from(atob(s), c=>c.charCodeAt(0)))
window.clearScreen=()=>term.clear()
window.pasteText=s=>term.paste(s)
new ResizeObserver(()=>{if(box.offsetWidth>30 && box.offsetHeight>20)fit.fit()}).observe(box)
term.focus()
send({ready:true})
