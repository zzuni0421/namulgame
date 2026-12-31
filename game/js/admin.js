(()=>{"use strict";
const $=id=>document.getElementById(id),api=()=>window.namulAccount,db=()=>api()?.getClient(),session=()=>api()?.getSession(),esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
let checkedUser="",isAdmin=false;
function toast(m){api()?.toast(m)}
async function check(){
 const user=session()?.user;if(!user){checkedUser="";isAdmin=false;return}
 if(checkedUser===user.id)return;checkedUser=user.id;
 const{data,error}=await db().rpc("namul_is_admin");isAdmin=!error&&data===true;
 if(isAdmin)addButton();
}
function addButton(){
 const area=$("accountSlot");if(!area||area.querySelector("#namulAdminOpen"))return;
 const b=document.createElement("button");b.id="namulAdminOpen";b.type="button";b.className="glass-button glass-button-quiet";b.textContent="관리자";b.addEventListener("click",open);area.querySelector(".account-pill")?.append(b);
}
function ensureModal(){
 if($("namulAdminModal"))return;
 const m=document.createElement("div");m.id="namulAdminModal";m.className="modal-backdrop";m.hidden=true;
 m.innerHTML='<section class="modal glass-modal namul-admin-panel" role="dialog" aria-modal="true"><button type="button" class="modal-close" id="namulAdminClose" aria-label="닫기">×</button><div class="modal-eyebrow">NAMULGAME CONTROL</div><h2>관리자 서비스</h2><div class="namul-admin-grid"><section><h3>공지 등록</h3><input id="adminNoticeTitle" class="nickname-input" maxlength="80" placeholder="공지 제목"><select id="adminNoticeCategory" class="nickname-input"><option>공지</option><option>업데이트</option><option>이벤트</option></select><textarea id="adminNoticeBody" class="nickname-input" rows="4" maxlength="2000" placeholder="공지 내용을 입력하세요."></textarea><button id="adminNoticeSave" class="provider-button nickname-submit" type="button">공지 게시</button></section><section><h3>회원 관리</h3><p class="admin-help">최근 활동 회원 최대 200명 · 이용 제한 및 해제</p><button id="adminUsersRefresh" class="glass-button" type="button">회원 목록 새로고침</button><div id="adminUsers" class="admin-users">목록을 불러오는 중...</div></section></div><p class="admin-foot">관리자 권한은 Supabase의 관리자 등록 테이블로 확인합니다.</p></section>';
 document.body.append(m);$("namulAdminClose").onclick=()=>m.hidden=true;
 $("adminNoticeSave").onclick=publish;$("adminUsersRefresh").onclick=users;
}
async function open(){if(!isAdmin)return;ensureModal();$("namulAdminModal").hidden=false;await users()}
async function publish(){
 const title=$("adminNoticeTitle").value.trim(),body=$("adminNoticeBody").value.trim(),category=$("adminNoticeCategory").value,b=$("adminNoticeSave");
 if(title.length<2||body.length<2){toast("제목과 내용을 입력해 주세요.");return}
 b.disabled=true;const{error}=await db().rpc("namul_admin_publish_notice",{p_title:title,p_body:body,p_category:category});b.disabled=false;
 if(error){toast("공지 등록 실패: "+error.message);return}
 $("adminNoticeTitle").value="";$("adminNoticeBody").value="";toast("공지를 게시했어요.");
}
async function users(){
 const root=$("adminUsers");if(!root)return;root.textContent="회원 목록을 불러오는 중...";
 const{data,error}=await db().rpc("namul_admin_users");if(error){root.textContent="회원 목록 오류: "+error.message;return}
 if(!data?.length){root.textContent="등록된 회원이 없습니다.";return}
 root.innerHTML=data.map(x=>'<article class="admin-user"><div><b>'+esc(x.nickname||"닉네임 없음")+'</b><small>'+esc(x.user_id)+'</small><small>'+(x.banned?"이용 제한 중":"정상 이용")+(x.ban_reason?" · "+esc(x.ban_reason):"")+'</small></div><button type="button" data-user="'+esc(x.user_id)+'" data-ban="'+(!x.banned)+'">'+(x.banned?"제한 해제":"이용 제한")+'</button></article>').join("");
 root.querySelectorAll("button[data-user]").forEach(b=>b.addEventListener("click",async()=>{
  const banned=b.dataset.ban==="true",reason=banned?(prompt("이용 제한 사유를 입력하세요. (선택)")||"관리자 조치"):null;
  b.disabled=true;const{error:e}=await db().rpc("namul_admin_set_ban",{p_user_id:b.dataset.user,p_banned:banned,p_reason:reason});
  if(e)toast("처리 실패: "+e.message);else toast(banned?"계정을 이용 제한했어요.":"이용 제한을 해제했어요.");
  await users();
 }));
}
function init(){setInterval(check,1200);check();const slot=$("accountSlot");if(slot)new MutationObserver(()=>{if(isAdmin)addButton()}).observe(slot,{childList:true,subtree:true});}
if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();