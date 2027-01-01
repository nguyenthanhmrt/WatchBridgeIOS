import Foundation

/// Single-file, zero-dependency HTML/CSS/JS WatchBridge Web OS served directly by iPhone iOS 15.8 (port 49268)
/// so Apple Watch watchOS 26.5 can connect via Safari/WebKit/uBrowser with ZERO Watch app sideloading.
enum WatchWebOSAssets {
    static let htmlPage: String = """
<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
<title>WatchBridge</title>
<style>
:root{--bg:#000;--card:#18181b;--card2:#242429;--orange:#ff9f0a;--zalo:#0068ff;--green:#30d158;--red:#ff375f;--cyan:#00d9f5;--txt:#fff;--muted:#8e8e93}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent;user-select:none}
html,body{margin:0;padding:0;background:var(--bg);color:var(--txt);font-family:-apple-system,BlinkMacSystemFont,sans-serif;overflow-x:hidden}
body{padding:6px 6px 54px 6px}
.top{display:flex;align-items:center;justify-content:space-between;font-size:11px;padding:2px 4px 6px}
.pill{display:inline-flex;align-items:center;gap:4px;padding:2px 7px;border-radius:99px;background:rgba(48,209,88,.18);color:var(--green);font-weight:700;font-size:10px}
.pill.off{background:rgba(255,159,10,.18);color:var(--orange)}
.dot{width:6px;height:6px;border-radius:50%;background:currentColor}
.card{background:var(--card);border:1px solid rgba(255,255,255,.08);border-radius:14px;padding:9px;margin-bottom:8px}
.page{display:none}.page.active{display:block}
.face{text-align:center;padding:12px 6px}
.face-date{font-size:11px;font-weight:700;color:var(--orange);letter-spacing:.3px}
.face-time{font-size:44px;font-weight:800;line-height:1.05;margin:4px 0;font-variant-numeric:tabular-nums}
.face-sec{font-size:11px;color:var(--muted);font-variant-numeric:tabular-nums}
.chips{display:flex;justify-content:center;gap:6px;flex-wrap:wrap;margin-top:8px}
.chip{font-size:10px;font-weight:700;padding:3px 7px;border-radius:99px;background:var(--card2)}
.chip.zalo{background:rgba(0,104,255,.22);color:#4da3ff}
.chip.grn{background:rgba(48,209,88,.2);color:var(--green)}
.btn{display:inline-flex;align-items:center;justify-content:center;border:none;border-radius:11px;padding:8px 10px;font-size:12px;font-weight:700;color:#fff;background:var(--card2);cursor:pointer;min-height:36px}
.btn.full{width:100%}.btn.orange{background:var(--orange);color:#000}.btn.zalo{background:var(--zalo)}.btn.red{background:var(--red)}.btn.green{background:var(--green);color:#000}.btn.cyan{background:var(--cyan);color:#000}
.row{display:flex;gap:6px;align-items:center}.row>*{flex:1}
.notif{background:var(--card);border-radius:12px;padding:8px;margin-bottom:6px;border-left:3px solid var(--orange)}
.notif.zalo{border-left-color:var(--zalo)}
.notif-h{display:flex;justify-content:space-between;font-size:10px;font-weight:700;margin-bottom:2px}
.notif-t{font-size:12px;font-weight:700;margin-bottom:2px}
.notif-b{font-size:11px;color:#d1d1d6;line-height:1.3}
input[type=text],input[type=password]{width:100%;padding:8px;border-radius:10px;border:1px solid rgba(255,255,255,.15);background:var(--card2);color:#fff;font-size:12px;margin-bottom:6px}
video{width:100%;border-radius:12px;background:#000;max-height:210px;display:block}
.cam-img{width:100%;border-radius:10px;background:#111;min-height:95px;object-fit:cover;display:block;margin-bottom:6px}
.nav{position:fixed;left:0;right:0;bottom:0;height:48px;background:rgba(15,15,18,.96);border-top:1px solid rgba(255,255,255,.1);display:flex;z-index:20}
.nav button{flex:1;background:none;border:none;color:var(--muted);font-size:10px;font-weight:700;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:1px;padding:2px}
.nav button.active{color:var(--orange)}
.nav span.ico{font-size:15px;line-height:1}
.overlay{position:fixed;inset:0;background:rgba(0,0,0,.96);z-index:50;display:none;flex-direction:column;align-items:center;justify-content:center;padding:12px;text-align:center}
.overlay.show{display:flex}
.flash{background:#fff;color:#000}
.toast{position:fixed;top:6px;left:6px;right:6px;z-index:40;background:#0b1324;border:1.5px solid var(--zalo);border-radius:12px;padding:8px;display:none}
.toast.show{display:block}
.small{font-size:10px;color:var(--muted)}
</style>
</head>
<body>
<div class="top">
  <span id="livePill" class="pill off"><span class="dot"></span><span id="liveTxt">Đang nối...</span></span>
  <span id="phoneBatt" class="small">iPhone --%</span>
</div>

<div id="toast" class="toast" onclick="openTab('notifs')">
  <div id="toastTitle" style="font-size:11px;font-weight:800;color:#4da3ff">Zalo</div>
  <div id="toastBody" style="font-size:11px;color:#fff"></div>
</div>

<!-- TAB 1: WATCH FACE -->
<div id="tab-face" class="page active">
  <div class="card face">
    <div id="faceDate" class="face-date">--/--</div>
    <div id="faceTime" class="face-time">--:--</div>
    <div id="faceSec" class="face-sec">00 giây • LIVE</div>
    <div class="chips">
      <span id="chipZalo" class="chip zalo">Zalo: 0</span>
      <span id="chipBatt" class="chip grn">iPhone: --%</span>
    </div>
  </div>
  <div class="row" style="margin-bottom:6px">
    <button class="btn orange" onclick="sendCmd({cmd:'ping'})">🔔 Tìm iPhone</button>
    <button class="btn" onclick="toggleFlash(true)">🔦 Đèn pin</button>
  </div>
  <div class="card" id="miniMedia">
    <div style="font-size:11px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis" id="mediaTitle">Chưa phát nhạc</div>
    <div class="small" id="mediaArtist">iPhone iOS 15.8</div>
    <div class="row" style="margin-top:6px">
      <button class="btn" onclick="sendCmd({cmd:'media',action:'previousTrack'})">⏮</button>
      <button class="btn orange" onclick="sendCmd({cmd:'media',action:'playPause'})">⏯</button>
      <button class="btn" onclick="sendCmd({cmd:'media',action:'nextTrack'})">⏭</button>
    </div>
  </div>
</div>

<!-- TAB 2: ZALO & NOTIFICATIONS -->
<div id="tab-notifs" class="page">
  <div id="replyBox" class="card" style="display:none">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px">
      <strong id="replyHeader" style="font-size:11px;color:#4da3ff">Trả lời Zalo</strong>
      <button class="btn" style="padding:2px 8px;min-height:24px;font-size:10px" onclick="closeReply()">Đóng</button>
    </div>
    <input id="replyInput" type="text" placeholder="Nói hoặc nhập trả lời...">
    <button class="btn zalo full" style="margin-bottom:6px" onclick="submitCustomReply()">Gửi trả lời</button>
    <div id="quickReplyList"></div>
  </div>
  <div id="notifList"></div>
</div>

<!-- TAB 3: VIDEO / YOUTUBE / TIKTOK -->
<div id="tab-video" class="page">
  <div id="playerWrap" class="card" style="display:none">
    <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:4px">
      <span id="vidPlatform" class="chip" style="background:var(--red);color:#fff">YouTube</span>
      <button class="btn red" style="padding:2px 8px;min-height:24px;font-size:10px" onclick="stopVideo()">Đóng</button>
    </div>
    <video id="vplayer" playsinline webkit-playsinline controls autoplay></video>
    <div id="vidTitle" style="font-size:11px;font-weight:700;margin:5px 0 4px;line-height:1.25"></div>
    <div class="row">
      <button class="btn" onclick="sendCmd({cmd:'videoControl',action:'previousItem'})">⏮</button>
      <button class="btn" onclick="seekLocal(-10)">-10s</button>
      <button class="btn orange" onclick="togglePlayLocal()">⏯</button>
      <button class="btn" onclick="seekLocal(10)">+10s</button>
      <button class="btn" onclick="sendCmd({cmd:'videoControl',action:'nextItem'})">⏭</button>
    </div>
  </div>
  <div class="card">
    <div style="font-size:11px;font-weight:700;margin-bottom:5px">Tìm YouTube / Xem TikTok</div>
    <input id="ytQuery" type="text" placeholder="Nhập từ khóa YouTube hoặc link...">
    <div class="row" style="margin-bottom:6px">
      <button class="btn red" onclick="searchYT()">Tìm YT</button>
      <button class="btn cyan" onclick="quickYT('Nhạc trẻ remix')">Remix</button>
      <button class="btn" onclick="quickYT('Tin tức hôm nay')">Tin tức</button>
    </div>
    <div id="ytResults"></div>
  </div>
</div>

<!-- TAB 4: CAMERA REMOTE -->
<div id="tab-cam" class="page">
  <div class="card">
    <img id="camImg" class="cam-img" alt="Camera Preview">
    <div class="row" style="margin-bottom:6px">
      <button class="btn green" onclick="sendCmd({cmd:'camera',action:'openPreview'})">Mở Cam</button>
      <button class="btn red" onclick="sendCmd({cmd:'camera',action:'closePreview'})">Tắt Cam</button>
    </div>
    <div class="row">
      <button class="btn orange" onclick="sendCmd({cmd:'camera',action:'captureTimer3s'})">Chụp 3s</button>
      <button class="btn" onclick="sendCmd({cmd:'camera',action:'captureNow'})">Chụp ngay</button>
      <button class="btn" onclick="sendCmd({cmd:'camera',action:'flipCamera'})">Đổi Cam</button>
    </div>
  </div>
</div>

<!-- TAB 5: SETTINGS & PIN -->
<div id="tab-set" class="page">
  <div class="card">
    <div style="font-size:12px;font-weight:700;margin-bottom:6px">Cài đặt nhanh</div>
    <div class="row" style="margin-bottom:6px">
      <button class="btn" onclick="sendCmd({cmd:'toggle',key:'doNotDisturb'})">🌙 DND</button>
      <button class="btn" onclick="sendCmd({cmd:'toggle',key:'theaterMode'})">🎭 Rạp hát</button>
    </div>
    <button class="btn full" style="margin-bottom:8px" onclick="toggleFlash(true)">🔦 Đèn pin toàn màn hình</button>
    <div class="small" style="margin-bottom:4px">Mã PIN ghép đôi iPhone iOS 15.8</div>
    <input id="pinInput" type="text" placeholder="6 chữ số (vd: 265158)">
    <button class="btn orange full" onclick="savePin()">Lưu mã PIN & Kết nối</button>
  </div>
</div>

<!-- INCOMING CALL OVERLAY -->
<div id="callOverlay" class="overlay">
  <div id="callSource" style="font-size:11px;color:var(--green);font-weight:700">Cuộc gọi đến</div>
  <div id="callName" style="font-size:18px;font-weight:800;margin:6px 0">Người gọi</div>
  <div id="callHandle" class="small" style="margin-bottom:14px"></div>
  <div class="row" style="width:100%;max-width:190px;margin-bottom:8px">
    <button class="btn red" onclick="sendCmd({cmd:'callAction',action:'decline'})">Từ chối</button>
    <button class="btn green" onclick="sendCmd({cmd:'callAction',action:'accept'})">Nghe</button>
  </div>
  <button class="btn orange" onclick="sendCmd({cmd:'callAction',action:'busyReply',text:'Đang bận, lát mình gọi lại nhé!'})">Bận, gọi lại sau</button>
</div>

<!-- FLASHLIGHT OVERLAY -->
<div id="flashOverlay" class="overlay flash" onclick="toggleFlash(false)">
  <div style="font-weight:800;font-size:14px">Chạm để tắt đèn pin</div>
</div>

<nav class="nav">
  <button id="nav-face" class="active" onclick="openTab('face')"><span class="ico">⌚</span>Giờ</button>
  <button id="nav-notifs" onclick="openTab('notifs')"><span class="ico">💬</span>Zalo</button>
  <button id="nav-video" onclick="openTab('video')"><span class="ico">▶</span>Video</button>
  <button id="nav-cam" onclick="openTab('cam')"><span class="ico">📷</span>Cam</button>
  <button id="nav-set" onclick="openTab('set')"><span class="ico">⚙</span>Cài</button>
</nav>

<script>
const urlPin = new URLSearchParams(location.search).get('pin');
if (urlPin) localStorage.setItem('wb_pin', urlPin);
let pin = localStorage.getItem('wb_pin') || '265158';
document.getElementById('pinInput').value = pin;

let clockOffsetMs = 0, lastNotifId = '', currentVideoId = '', selectedNotif = null, cachedReplies = [];
const accentMap = {orange:'#ff9f0a',zalo_blue:'#0068ff',emerald:'#30d158',crimson:'#ff375f',cyan:'#00d9f5',white:'#ebebf0'};

function openTab(name){
  document.querySelectorAll('.page').forEach(p=>p.classList.remove('active'));
  document.querySelectorAll('.nav button').forEach(b=>b.classList.remove('active'));
  document.getElementById('tab-'+name).classList.add('active');
  document.getElementById('nav-'+name).classList.add('active');
  if(name==='notifs') document.getElementById('toast').classList.remove('show');
}
function savePin(){
  pin = document.getElementById('pinInput').value.trim();
  localStorage.setItem('wb_pin', pin);
  pollState();
}
function toggleFlash(on){
  document.getElementById('flashOverlay').classList.toggle('show', on);
}
async function sendCmd(obj){
  try{
    obj.pin = pin;
    await fetch('/api/cmd',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(obj)});
  }catch(e){}
}
function updateClock(){
  const d = new Date(Date.now() + clockOffsetMs);
  const hh = String(d.getHours()).padStart(2,'0');
  const mm = String(d.getMinutes()).padStart(2,'0');
  const ss = String(d.getSeconds()).padStart(2,'0');
  document.getElementById('faceTime').textContent = hh+':'+mm;
  document.getElementById('faceSec').textContent = ss+' giây • LIVE';
  const days = ['CN','T2','T3','T4','T5','T6','T7'];
  document.getElementById('faceDate').textContent = days[d.getDay()]+', '+String(d.getDate()).padStart(2,'0')+'/'+String(d.getMonth()+1).padStart(2,'0');
}
setInterval(updateClock, 500);
updateClock();

function openReply(n){
  selectedNotif = n;
  document.getElementById('replyBox').style.display='block';
  document.getElementById('replyHeader').textContent = 'Trả lời '+n.appName+': '+n.title;
  const list = document.getElementById('quickReplyList');
  list.innerHTML = cachedReplies.map(r=>'<button class="btn full" style="margin-bottom:4px;justify-content:flex-start;text-align:left;font-size:11px" onclick="sendQuickReplyText('+JSON.stringify(r)+')">'+escapeHtml(r)+'</button>').join('');
}
function closeReply(){ selectedNotif=null; document.getElementById('replyBox').style.display='none'; }
function submitCustomReply(){
  const val = document.getElementById('replyInput').value.trim();
  if(!val || !selectedNotif) return;
  sendQuickReplyText(val);
  document.getElementById('replyInput').value='';
}
function sendQuickReplyText(txt){
  if(!selectedNotif) return;
  sendCmd({cmd:'quickReply',recordID:selectedNotif.recordID,bundleID:selectedNotif.bundleID,title:selectedNotif.title,text:txt});
  closeReply();
}
function searchYT(){
  const q = document.getElementById('ytQuery').value.trim();
  if(!q) return;
  if(q.startsWith('http')){ sendCmd({cmd:'videoSelect',url:q}); return; }
  sendCmd({cmd:'videoSearch',query:q});
}
function quickYT(q){
  document.getElementById('ytQuery').value = q;
  sendCmd({cmd:'videoSearch',query:q});
}
function selectYT(url){ sendCmd({cmd:'videoSelect',url:url}); }
function stopVideo(){
  const v = document.getElementById('vplayer');
  v.pause(); v.removeAttribute('src'); v.load();
  currentVideoId='';
  document.getElementById('playerWrap').style.display='none';
  sendCmd({cmd:'videoControl',action:'stop'});
}
function seekLocal(sec){
  const v = document.getElementById('vplayer');
  if(!isNaN(v.currentTime)) v.currentTime = Math.max(0, v.currentTime + sec);
  sendCmd({cmd:'videoControl',action:sec>0?'seekForward10':'seekBackward10'});
}
function togglePlayLocal(){
  const v = document.getElementById('vplayer');
  if(v.paused){ v.play().catch(()=>{}); sendCmd({cmd:'videoControl',action:'play'}); }
  else { v.pause(); sendCmd({cmd:'videoControl',action:'pause'}); }
}
function escapeHtml(s){ return String(s||'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }

async function pollState(){
  const t0 = Date.now();
  try{
    const res = await fetch('/api/state?pin='+encodeURIComponent(pin), {cache:'no-store'});
    if(!res.ok) throw new Error('err');
    const st = await res.json();
    const rtt = Math.max(1, Date.now() - t0);
    clockOffsetMs = (st.phoneEpochMs || Date.now()) - Date.now();

    const pill = document.getElementById('livePill');
    pill.classList.remove('off');
    document.getElementById('liveTxt').textContent = 'LIVE • '+rtt+'ms';
    document.getElementById('phoneBatt').textContent = 'iPhone '+st.phoneBattery+'%';
    document.getElementById('chipBatt').textContent = 'iPhone: '+st.phoneBattery+'%';
    document.getElementById('chipZalo').textContent = 'Zalo: '+(st.zaloCount||0);

    if(st.faceAccent && accentMap[st.faceAccent]){
      document.getElementById('faceDate').style.color = accentMap[st.faceAccent];
    }
    if(st.flashlightOn !== undefined && st.flashlightOn){ toggleFlash(true); }

    if(st.media){
      document.getElementById('mediaTitle').textContent = st.media.title || 'Chưa phát nhạc';
      document.getElementById('mediaArtist').textContent = (st.media.artist||'') + (st.media.isPlaying?' • Đang phát':'');
    }

    cachedReplies = st.quickReplies || [];
    const notifs = st.notifications || [];
    if(notifs.length > 0 && notifs[0].id !== lastNotifId){
      if(lastNotifId !== ''){
        const n0 = notifs[0];
        document.getElementById('toastTitle').textContent = n0.appName+' • '+n0.title;
        document.getElementById('toastBody').textContent = n0.body;
        document.getElementById('toast').classList.add('show');
        setTimeout(()=>document.getElementById('toast').classList.remove('show'), 5000);
      }
      lastNotifId = notifs[0].id;
    }
    const nl = document.getElementById('notifList');
    if(notifs.length===0){
      nl.innerHTML = '<div class="card small" style="text-align:center">Chưa có thông báo Zalo / App nào từ iPhone.</div>';
    } else {
      nl.innerHTML = notifs.map((n,i)=>{
        const isZ = (n.bundleID||'').toLowerCase().includes('zingalo') || (n.appName||'').toLowerCase().includes('zalo');
        return '<div class="notif '+(isZ?'zalo':'')+'" onclick="openReply(window._notifs['+i+'])">'
          +'<div class="notif-h"><span style="color:'+(isZ?'#4da3ff':'#ff9f0a')+'">'+escapeHtml(n.appName)+'</span></div>'
          +'<div class="notif-t">'+escapeHtml(n.title)+'</div>'
          +'<div class="notif-b">'+escapeHtml(n.body)+'</div></div>';
      }).join('');
      window._notifs = notifs;
    }

    // Incoming Call overlay
    const co = document.getElementById('callOverlay');
    if(st.activeCall && st.activeCall.isActive){
      document.getElementById('callSource').textContent = st.activeCall.sourceApp || 'Cuộc gọi đến';
      document.getElementById('callName').textContent = st.activeCall.callerName || 'Cuộc gọi đến';
      document.getElementById('callHandle').textContent = st.activeCall.callerHandle || '';
      co.classList.add('show');
    } else {
      co.classList.remove('show');
    }

    // Active Video / YouTube / TikTok
    if(st.activeVideo && st.activeVideo.streamURL){
      document.getElementById('playerWrap').style.display='block';
      document.getElementById('vidPlatform').textContent = st.activeVideo.platform;
      document.getElementById('vidTitle').textContent = st.activeVideo.title;
      const v = document.getElementById('vplayer');
      if(currentVideoId !== st.activeVideo.id){
        currentVideoId = st.activeVideo.id;
        v.src = st.activeVideo.streamURL;
        v.play().catch(()=>{});
        openTab('video');
      } else {
        if(st.activeVideoIsPlaying && v.paused) v.play().catch(()=>{});
        if(!st.activeVideoIsPlaying && !v.paused) v.pause();
      }
    } else if(currentVideoId !== ''){
      const v = document.getElementById('vplayer');
      v.pause(); v.removeAttribute('src'); v.load();
      currentVideoId = '';
      document.getElementById('playerWrap').style.display='none';
    }

    // YouTube Search Results
    const yr = document.getElementById('ytResults');
    const items = st.youtubeResults || [];
    yr.innerHTML = items.map(it=>'<button class="btn full" style="margin-bottom:5px;justify-content:flex-start;text-align:left;display:block" onclick="selectYT('+JSON.stringify(it.sourceURL)+')">'
      +'<div style="font-size:11px;font-weight:700">'+escapeHtml(it.title)+'</div>'
      +'<div class="small">'+escapeHtml(it.author)+' • '+escapeHtml(it.durationText)+'</div></button>').join('');

    // Camera Remote Preview
    if(st.cameraFrameBase64){
      document.getElementById('camImg').src = 'data:image/jpeg;base64,'+st.cameraFrameBase64;
    }
  }catch(e){
    const pill = document.getElementById('livePill');
    pill.classList.add('off');
    document.getElementById('liveTxt').textContent = 'Mất nối iPhone';
  }
}
setInterval(pollState, 750);
pollState();
</script>
</body>
</html>
"""
}
