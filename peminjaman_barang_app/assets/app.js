document.querySelectorAll('[data-confirm]').forEach(el=>el.addEventListener('click',e=>{if(!confirm(el.dataset.confirm))e.preventDefault()}));
document.querySelectorAll('.alert').forEach(el=>setTimeout(()=>{el.style.opacity='0';el.style.transition='.4s';setTimeout(()=>el.remove(),450)},5000));
document.querySelectorAll('[data-search]').forEach(input=>input.addEventListener('input',()=>{const target=document.querySelector(input.dataset.search);const q=input.value.toLowerCase();target.querySelectorAll('tbody tr').forEach(row=>row.style.display=row.innerText.toLowerCase().includes(q)?'':'none')}));

const code39={
    '0':'nnnwwnwnn','1':'wnnwnnnnw','2':'nnwwnnnnw','3':'wnwwnnnnn','4':'nnnwwnnnw',
    '5':'wnnwwnnnn','6':'nnwwwnnnn','7':'nnnwnnwnw','8':'wnnwnnwnn','9':'nnwwnnwnn',
    'A':'wnnnnwnnw','B':'nnwnnwnnw','C':'wnwnnwnnn','D':'nnnnwwnnw','E':'wnnnwwnnn',
    'F':'nnwnwwnnn','G':'nnnnnwwnw','H':'wnnnnwwnn','I':'nnwnnwwnn','J':'nnnnwwwnn',
    'K':'wnnnnnnww','L':'nnwnnnnww','M':'wnwnnnnwn','N':'nnnnwnnww','O':'wnnnwnnwn',
    'P':'nnwnwnnwn','Q':'nnnnnnwww','R':'wnnnnnwwn','S':'nnwnnnwwn','T':'nnnnwnwwn',
    'U':'wwnnnnnnw','V':'nwwnnnnnw','W':'wwwnnnnnn','X':'nwnnwnnnw','Y':'wwnnwnnnn',
    'Z':'nwwnwnnnn','-':'nwnnnnwnw','.':'wwnnnnwnn',' ':'nwwnnnwnn','$':'nwnwnwnnn',
    '/':'nwnwnnnwn','+':'nwnnnwnwn','%':'nnnwnwnwn','*':'nwnnwnwnn'
};
const svgNamespace='http://www.w3.org/2000/svg';

function renderBarcode(svg){
    const value=(svg.dataset.barcode||'').toUpperCase();
    const encoded='*'+value+'*';
    if(!value||Array.from(encoded).some(char=>!code39[char])){
        svg.classList.add('barcode-invalid');
        svg.setAttribute('aria-label','Kode tidak didukung barcode Code 39');
        const message=document.createElementNS(svgNamespace,'text');
        message.setAttribute('x','2');
        message.setAttribute('y','25');
        message.textContent='Kode tidak didukung';
        svg.appendChild(message);
        return;
    }

    let x=10;
    const bars=[];
    Array.from(encoded).forEach((char,index)=>{
        Array.from(code39[char]).forEach((width,part)=>{
            const size=width==='w'?3:1;
            if(part%2===0)bars.push({x,width:size});
            x+=size;
        });
        if(index<encoded.length-1)x+=1;
    });

    svg.setAttribute('viewBox','0 0 '+(x+10)+' 50');
    svg.setAttribute('preserveAspectRatio','none');
    bars.forEach(bar=>{
        const rect=document.createElementNS(svgNamespace,'rect');
        rect.setAttribute('x',bar.x);
        rect.setAttribute('y','0');
        rect.setAttribute('width',bar.width);
        rect.setAttribute('height','50');
        rect.setAttribute('fill','#000');
        svg.appendChild(rect);
    });
}

document.querySelectorAll('[data-barcode]').forEach(renderBarcode);

function printBarcodeLabels(id){
    const labels=Array.from(document.querySelectorAll('.barcode-label'));
    labels.forEach(label=>label.classList.toggle('print-target',id!==null&&label.dataset.productId===id));
    document.body.classList.add('print-barcode');
    document.body.classList.toggle('print-one-barcode',id!==null);
    window.print();
}

function finishBarcodePrint(){
    document.body.classList.remove('print-barcode');
    document.body.classList.remove('print-one-barcode');
    document.querySelectorAll('.barcode-label.print-target').forEach(label=>label.classList.remove('print-target'));
}

document.querySelectorAll('[data-print-barcode]').forEach(button=>button.addEventListener('click',()=>printBarcodeLabels(button.dataset.printBarcode)));
document.querySelectorAll('[data-print-all-barcode]').forEach(button=>button.addEventListener('click',()=>printBarcodeLabels(null)));
window.addEventListener('afterprint',finishBarcodePrint);
