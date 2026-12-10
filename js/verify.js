
/* ===== certificate verification (public) ===== */
document.getElementById('verify-form').addEventListener('submit',async e=>{
  e.preventDefault();
  const code=document.getElementById('v-code').value.trim().toUpperCase();
  const res=document.getElementById('v-result');
  try{
    const result=await Store.functions.httpsCallable('verify-certificate')({code});
    const cert=result.data?.certificate;
    if(result.data?.valid&&cert){
      res.className='verify-result ok';
      res.innerHTML=`<div class="cert-display">
        <p style="color:var(--gold);font-weight:800;letter-spacing:.12em;font-size:.8rem;margin-bottom:8px">✓ ${t('verify_found')}</p>
        <h2>${esc(cert.studentName_en||'')}</h2>
        <p class="muted">${t('program')}: <b>${esc((DEPTS[cert.program]&&DEPTS[cert.program][Vis.lang])||cert.program||'')}</b></p>
        <p class="muted">${t('issued_on')}: <b>${fmtDate(cert.date)}</b></p>
        <p class="muted" style="font-size:.85rem">${t('code')}: ${esc(cert.code)}</p>
      </div>`;
    }else{
      res.className='verify-result bad';
      res.innerHTML=`<p style="font-weight:700;color:var(--red)">✕ ${t('verify_invalid')}</p>`;
    }
  }catch(error){
    res.className='verify-result bad';
    res.textContent=t(error?.context?.status===429?'verify_rate_limited':'verify_unavailable');
  }
});
mountLangSwitch('lang-switch');
mountThemeToggle('.theme-toggle');
boot(()=>{});
