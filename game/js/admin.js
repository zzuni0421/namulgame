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
 m.innerHTML='<section class="modal glass-modal namul-admin-panel" role="dialog" aria-modal="true"><button type="button" class="modal-close" id="namulAdminClose" aria-label="닫기">×</button><div class="modal-eyebrow">NAMULGAME CONTROL</div><h2>관리자 서비스</h2><div id="adminStats" class="admin-stats"><div>통계를 불러오는 중...</div></div><div class="namul-admin-grid"><section><h3>나물코인 관리</h3><p class="admin-help">회원을 선택하고 지급 또는 회수할 코인을 입력하세요. 회수는 음수로 입력합니다.</p><select id="adminCoinUser" class="nickname-input"><option value="">회원을 선택하세요</option></select><input id="adminCoinAmount" class="nickname-input" type="number" min="-1000000000" max="1000000000" step="1" placeholder="코인 수량 (예: 500 또는 -100)"><input id="adminCoinReason" class="nickname-input" maxlength="120" placeholder="지급/회수 사유"><button id="adminCoinApply" class="provider-button nickname-submit" type="button">코인 적용</button><h3 style="margin-top:22px">최근 코인 변동</h3><div id="adminCoinHistory" class="admin-users">내역을 불러오는 중...</div></section><section><h3>회원 검색 및 권한</h3><input id="adminMemberSearch" class="nickname-input" placeholder="닉네임 또는 회원 ID 검색"><button id="adminMemberSearchBtn" class="glass-button" type="button">회원 검색</button><div id="adminMemberResults" class="admin-users"></div></section><section><h3>공지 등록</h3><input id="adminNoticeTitle" class="nickname-input" maxlength="80" placeholder="공지 제목"><select id="adminNoticeCategory" class="nickname-input"><option>공지</option><option>업데이트</option><option>이벤트</option></select><textarea id="adminNoticeBody" class="nickname-input" rows="4" maxlength="2000" placeholder="공지 내용을 입력하세요."></textarea><button id="adminNoticeSave" class="provider-button nickname-submit" type="button">공지 게시</button><h3 style="margin-top:20px">공지 관리</h3><div id="adminNoticeList" class="admin-users">공지 목록을 불러오는 중...</div></section><section><h3>운영 기록</h3><div id="adminAuditList" class="admin-users">기록을 불러오는 중...</div></section><section><h3>회원 관리</h3><p class="admin-help">최근 활동 회원 최대 200명 · 이용 제한 및 해제</p><button id="adminUsersRefresh" class="glass-button" type="button">회원 목록 새로고침</button><div id="adminUsers" class="admin-users">목록을 불러오는 중...</div></section></div><p class="admin-foot">관리자 권한은 Supabase의 관리자 등록 테이블로 확인합니다.</p></section>';
 document.body.append(m);$("namulAdminClose").onclick=()=>m.hidden=true;
 $("adminNoticeSave").onclick=publish;$("adminUsersRefresh").onclick=users;$("adminCoinApply").onclick=adjustCoins;$("adminMemberSearchBtn").onclick=searchMembers;
}
async function open(){if(!isAdmin)return;ensureModal();$("namulAdminModal").hidden=false;await Promise.all([users(),stats(),coinHistory(),notices(),auditLog()])}
async function publish(){
 const title=$("adminNoticeTitle").value.trim(),body=$("adminNoticeBody").value.trim(),category=$("adminNoticeCategory").value,b=$("adminNoticeSave");
 if(title.length<2||body.length<2){toast("제목과 내용을 입력해 주세요.");return}
 b.disabled=true;const{error}=await db().rpc("namul_admin_publish_notice",{p_title:title,p_body:body,p_category:category});b.disabled=false;
 if(error){toast("공지 등록 실패: "+error.message);return}
 $("adminNoticeTitle").value="";$("adminNoticeBody").value="";toast("공지를 게시했어요.");await notices();
}
async function users(){
 const root=$("adminUsers");if(!root)return;root.textContent="회원 목록을 불러오는 중...";
 const{data,error}=await db().rpc("namul_admin_users");if(error){root.textContent="회원 목록 오류: "+error.message;return}
 if(!data?.length){root.textContent="등록된 회원이 없습니다.";return}
 const picker=$("adminCoinUser");if(picker){const old=picker.value;picker.innerHTML='<option value="">회원을 선택하세요</option>'+data.map(x=>'<option value="'+esc(x.user_id)+'">'+esc(x.nickname||"닉네임 없음")+' · '+(x.banned?"정지":"정상")+'</option>').join("");if(data.some(x=>x.user_id===old))picker.value=old;}root.innerHTML=data.map(x=>'<article class="admin-user"><div><b>'+esc(x.nickname||"닉네임 없음")+'</b><small>'+esc(x.user_id)+'</small><small>'+(x.banned?"이용 제한 중":"정상 이용")+(x.ban_reason?" · "+esc(x.ban_reason):"")+'</small></div><button type="button" data-user="'+esc(x.user_id)+'" data-ban="'+(!x.banned)+'">'+(x.banned?"제한 해제":"이용 제한")+'</button></article>').join("");
 root.querySelectorAll("button[data-user]").forEach(b=>b.addEventListener("click",async()=>{
  const banned=b.dataset.ban==="true",reason=banned?(prompt("이용 제한 사유를 입력하세요. (선택)")||"관리자 조치"):null;
  b.disabled=true;const{error:e}=await db().rpc("namul_admin_set_ban",{p_user_id:b.dataset.user,p_banned:banned,p_reason:reason});
  if(e)toast("처리 실패: "+e.message);else toast(banned?"계정을 이용 제한했어요.":"이용 제한을 해제했어요.");
  await users();
 }));
}
async function searchMembers(){
 const q=$("adminMemberSearch").value.trim(),root=$("adminMemberResults");root.textContent="검색 중...";
 const{data,error}=await db().rpc("namul_admin_search_users",{p_query:q});
 if(error){root.textContent="검색 오류: "+error.message;return}
 if(!data?.length){root.textContent="검색 결과가 없습니다.";return}
 root.innerHTML=data.map(x=>'<article class="admin-user"><div><b>'+esc(x.nickname||"닉네임 없음")+'</b><small>'+esc(x.user_id)+'</small><small>'+Number(x.coins).toLocaleString()+' 코인 · '+(x.banned?"정지":"정상")+'</small></div><button type="button" data-role-user="'+esc(x.user_id)+'" data-role="'+(!x.is_admin)+'">'+(x.is_admin?"관리자 해제":"관리자 지정")+'</button></article>').join("");
 root.querySelectorAll("[data-role-user]").forEach(b=>b.onclick=async()=>{const make=b.dataset.role==="true";if(!confirm(make?"이 회원에게 관리자 권한을 부여할까요?":"이 회원의 관리자 권한을 해제할까요?"))return;b.disabled=true;const{error:e}=await db().rpc("namul_admin_manage_role",{p_user_id:b.dataset.roleUser,p_make_admin:make});if(e)toast("권한 변경 실패: "+e.message);else toast("관리자 권한을 변경했어요.");await searchMembers();await auditLog()});
}
async function notices(){
 const root=$("adminNoticeList");if(!root)return;const{data,error}=await db().rpc("namul_admin_list_notices");if(error){root.textContent="공지 목록 오류: "+error.message;return}
 if(!data?.length){root.textContent="등록된 공지가 없습니다.";return}
 root.innerHTML=data.map(x=>'<article class="admin-user"><div><b>'+esc(x.title)+'</b><small>'+esc(x.category)+' · '+new Date(x.created_at).toLocaleString("ko-KR")+'</small></div><button type="button" data-notice="'+x.id+'">삭제</button></article>').join("");
 root.querySelectorAll("[data-notice]").forEach(b=>b.onclick=async()=>{if(!confirm("이 공지를 삭제할까요?"))return;b.disabled=true;const{error:e}=await db().rpc("namul_admin_delete_notice",{p_notice_id:Number(b.dataset.notice)});if(e)toast("삭제 실패: "+e.message);else toast("공지를 삭제했어요.");await notices();await stats();await auditLog()});
}
async function auditLog(){
 const root=$("adminAuditList");if(!root)return;const{data,error}=await db().rpc("namul_admin_audit_log");if(error){root.textContent="운영 기록 오류: "+error.message;return}
 if(!data?.length){root.textContent="아직 기록이 없습니다.";return}
 const names={admin_grant:"관리자 권한 부여",admin_revoke:"관리자 권한 회수",notice_delete:"공지 삭제"};
 root.innerHTML=data.slice(0,30).map(x=>'<article class="admin-user"><div><b>'+esc(names[x.action]||x.action)+'</b><small>'+esc(x.target_user_id||JSON.stringify(x.details||{}))+'</small><small>'+new Date(x.created_at).toLocaleString("ko-KR")+'</small></div></article>').join("");
}
async function adjustCoins(){
 const userId=$("adminCoinUser").value,amount=Number($("adminCoinAmount").value),reason=$("adminCoinReason").value.trim(),b=$("adminCoinApply");
 if(!userId){toast("대상 회원을 선택해 주세요.");return}
 if(!Number.isSafeInteger(amount)||amount===0||Math.abs(amount)>1000000000){toast("코인 수량을 확인해 주세요.");return}
 if(reason.length<2){toast("지급 또는 회수 사유를 2자 이상 입력해 주세요.");return}
 if(!confirm((amount>0?"나물코인 "+amount.toLocaleString()+"개를 지급":"나물코인 "+Math.abs(amount).toLocaleString()+"개를 회수")+"할까요?"))return;
 b.disabled=true;const{data,error}=await db().rpc("namul_admin_adjust_coins",{p_user_id:userId,p_amount:amount,p_reason:reason});b.disabled=false;
 if(error){toast("코인 처리 실패: "+error.message);return}
 $("adminCoinAmount").value="";toast("처리 완료 · 잔액 "+Number(data.balance).toLocaleString()+"개");
 await Promise.all([users(),stats(),coinHistory()]);
}
async function stats(){
 const root=$("adminStats");if(!root)return;const{data,error}=await db().rpc("namul_admin_dashboard_stats");
 if(error){root.textContent="통계 오류: "+error.message;return}
 const x=data?.[0];if(!x){root.textContent="통계가 없습니다.";return}
 root.innerHTML=[["전체 회원",Number(x.total_users).toLocaleString()+"명"],["이용 제한",Number(x.banned_users).toLocaleString()+"명"],["전체 보유 코인",Number(x.total_coins).toLocaleString()+"개"],["게시 공지",Number(x.notices).toLocaleString()+"개"]].map(v=>'<div><small>'+v[0]+'</small><b>'+v[1]+'</b></div>').join("");
}
async function coinHistory(){
 const root=$("adminCoinHistory");if(!root)return;const{data,error}=await db().rpc("namul_admin_recent_coin_history");
 if(error){root.textContent="내역 오류: "+error.message;return}
 if(!data?.length){root.textContent="코인 변동 내역이 없습니다.";return}
 root.innerHTML=data.slice(0,30).map(x=>'<article class="admin-user"><div><b>'+esc(x.nickname||"탈퇴/미확인 회원")+'</b><small>'+esc(x.reason||"")+'</small><small>'+new Date(x.created_at).toLocaleString("ko-KR")+'</small></div><strong class="'+(x.amount>=0?"coin-plus":"coin-minus")+'">'+(x.amount>0?"+":"")+Number(x.amount).toLocaleString()+'</strong></article>').join("");
}
function init(){setInterval(check,1200);check();const slot=$("accountSlot");if(slot)new MutationObserver(()=>{if(isAdmin)addButton()}).observe(slot,{childList:true,subtree:true});}
if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();