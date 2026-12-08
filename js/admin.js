/* Svastha Outdoor admin console */
const cfg = window.SVASTHA_CONFIG || {};
const ready = Boolean(cfg.supabaseUrl && cfg.supabaseAnonKey && window.supabase);
const db = ready ? window.supabase.createClient(cfg.supabaseUrl, cfg.supabaseAnonKey) : null;
let currentProfile = null;
let productsCache = [];
let ordersCache = [];
let selectedOrderId = null;
let toastTimer;
const $ = id => document.getElementById(id);
const money = amount => new Intl.NumberFormat("id-ID", { style:"currency", currency:"IDR", maximumFractionDigits:0 }).format(Number(amount)||0);
const dateText = value => value ? new Intl.DateTimeFormat("id-ID", { dateStyle:"medium" }).format(new Date(`${value}T00:00:00`)) : "—";
const dateTimeText = value => value ? new Intl.DateTimeFormat("id-ID", { dateStyle:"medium", timeStyle:"short" }).format(new Date(value)) : "—";
function esc(value) { return String(value ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"})[c]); }
function toast(message) { const el=$("toast"); el.textContent=message; el.classList.add("show"); clearTimeout(toastTimer); toastTimer=setTimeout(()=>el.classList.remove("show"),3000); }
function statusLabel(status) { return ({pending:"Menunggu",confirmed:"Dikonfirmasi",ready_for_pickup:"Siap diambil",ongoing:"Sedang disewa",returned:"Dikembalikan",cancelled:"Dibatalkan",waiting_proof:"Menunggu bukti",pending_verification:"Verifikasi",partially_paid:"DP terverifikasi",paid:"Lunas",rejected:"Ditolak",pay_on_pickup:"Cash saat ambil"})[status] || status || "—"; }
function statusClass(status) { if (["confirmed","ready_for_pickup","returned","partially_paid","paid"].includes(status)) return "green"; if (["pending","pending_verification","waiting_proof","pay_on_pickup","ongoing"].includes(status)) return "orange"; if (["cancelled","rejected"].includes(status)) return "red"; return ""; }
function showOnly(id) { ["login-view","access-denied","admin-view"].forEach(key=>$(key).classList.toggle("hidden",key!==id)); }

async function initialize() {
  if (!ready) {
    $("login-error").textContent = "Konfigurasi Supabase belum diisi. Lengkapi js/config.js terlebih dahulu.";
    showOnly("login-view");
    return;
  }
  const { data:{session} } = await db.auth.getSession();
  if (session) await onSignedIn(session.user);
  else showOnly("login-view");
  db.auth.onAuthStateChange((_event, session) => {
    if (session?.user) onSignedIn(session.user);
    else { currentProfile=null; showOnly("login-view"); }
  });
}

let profileCheckInFlight = null;
let profileCheckUserId = null;

function denyAdminAccess(message) {
  const messageEl = $("access-denied-message");
  if (messageEl) messageEl.textContent = message;
  console.error("Svastha admin access check:", message);
  showOnly("access-denied");
}

async function onSignedIn(user) {
  // Prevent duplicate profile reads when initialize() and INITIAL_SESSION fire together.
  if (profileCheckInFlight && profileCheckUserId === user.id) return profileCheckInFlight;
  profileCheckUserId = user.id;
  profileCheckInFlight = (async () => {
    let result;
    try {
      result = await db.from("profiles")
        .select("id,full_name,email,role")
        .eq("id", user.id)
        .maybeSingle();
    } catch (cause) {
      denyAdminAccess(`Akun ${user.email || "ini"} berhasil login, tetapi pemeriksaan profil gagal: ${cause?.message || cause}.`);
      return;
    }

    const { data: profile, error } = result || {};
    if (error) {
      denyAdminAccess(`Akun berhasil login, tetapi Supabase gagal membaca public.profiles. Detail: ${error.message}. Periksa izin SELECT dan kebijakan RLS untuk profil milik sendiri.`);
      return;
    }
    if (!profile) {
      denyAdminAccess(`Akun ${user.email || "ini"} berhasil login, tetapi baris public.profiles dengan id pengguna ini tidak ditemukan. Pastikan profiles.id sama persis dengan auth.users.id. ID login: ${user.id}.`);
      return;
    }
    if (!["admin", "super_admin"].includes(profile.role)) {
      denyAdminAccess(`Profil ditemukan untuk ${user.email || profile.email || "akun ini"}, tetapi role saat ini adalah "${profile.role}". Role yang diterima: admin atau super_admin. Muat ulang halaman setelah memperbaiki role.`);
      return;
    }

    currentProfile = profile;
    $("admin-name").textContent = profile.full_name || user.email;
    $("admin-email").textContent = user.email || profile.email || "";
    $("admin-avatar").textContent = (profile.full_name || user.email || "A").trim().charAt(0).toUpperCase();
    showOnly("admin-view");
    await loadDashboard();
    await loadSettings();
  })();

  try {
    await profileCheckInFlight;
  } finally {
    profileCheckInFlight = null;
    profileCheckUserId = null;
  }
}

async function signOut() { await db.auth.signOut(); }
async function queryOrders() {
  const { data,error } = await db.from("orders").select("*,order_items(id,product_name,quantity,selected_size,price_per_day,line_total)").order("created_at",{ascending:false}).limit(500);
  if (error) throw error;
  ordersCache=data||[];
  return ordersCache;
}
async function loadProducts() {
  const { data,error }=await db.from("products").select("*").order("created_at",{ascending:false});
  if(error) throw error;
  productsCache=data||[];
  return productsCache;
}

async function loadDashboard() {
  try {
    const [orders,products]=await Promise.all([queryOrders(),loadProducts()]);
    const revenue=orders.reduce((s,o)=>s+Number(o.amount_paid||0),0);
    const pending=orders.filter(o=>["pending","pending_verification","waiting_proof"].includes(o.order_status) || ["pending_verification","waiting_proof"].includes(o.payment_status)).length;
    $("stat-revenue").textContent=money(revenue);
    $("stat-orders").textContent=orders.length;
    $("stat-pending").textContent=pending;
    $("stat-products").textContent=products.filter(p=>p.is_active).length;
    $("pending-badge").textContent=pending;
    renderOrdersTable("recent-orders",orders.slice(0,7),false);
  } catch(error) { toast(`Gagal memuat dashboard: ${error.message}`); }
}

function renderOrdersTable(targetId,orders,showActions=true) {
  const target=$(targetId);
  if(!orders.length) { target.innerHTML='<div class="empty-state"><i class="fa-regular fa-folder-open"></i><p>Belum ada pesanan.</p></div>'; return; }
  target.innerHTML=`<table class="data-table"><thead><tr><th>Kode / Pelanggan</th><th>Tanggal ambil</th><th>Total</th><th>Pembayaran</th><th>Status pesanan</th><th></th></tr></thead><tbody>${orders.map(o=>`<tr>
    <td><span class="table-primary">${esc(o.order_code)}</span><span class="table-secondary">${esc(o.customer_name)} · ${esc(o.phone)}</span></td>
    <td>${dateText(o.pickup_date)}<span class="table-secondary">${esc(o.pickup_location)}</span></td>
    <td><span class="table-primary">${money(o.total_amount)}</span><span class="table-secondary">${esc(o.payment_method?.toUpperCase())}</span></td>
    <td><span class="status-pill ${statusClass(o.payment_status)}">${esc(statusLabel(o.payment_status))}</span></td>
    <td><span class="status-pill ${statusClass(o.order_status)}">${esc(statusLabel(o.order_status))}</span></td>
    <td>${showActions?`<button class="action-btn" data-order="${esc(o.id)}">Detail</button>`:`<button class="action-btn" data-order="${esc(o.id)}">Lihat</button>`}</td>
  </tr>`).join("")}</tbody></table>`;
  target.querySelectorAll("[data-order]").forEach(button=>button.addEventListener("click",()=>openOrder(button.dataset.order)));
}

async function refreshOrders() {
  try {
    const orders=ordersCache.length ? ordersCache : await queryOrders();
    const search=$("order-search").value.toLowerCase().trim();
    const filter=$("order-filter").value;
    const filtered=orders.filter(o=>(filter==="all" || o.order_status===filter) && (!search || [o.order_code,o.customer_name,o.phone].some(v=>String(v||"").toLowerCase().includes(search))));
    renderOrdersTable("orders-table",filtered,true);
    const pending=orders.filter(o=>["pending","pending_verification","waiting_proof"].includes(o.order_status) || ["pending_verification","waiting_proof"].includes(o.payment_status)).length;
    $("pending-badge").textContent=pending;
  } catch(error) { toast(`Gagal memuat pesanan: ${error.message}`); }
}

async function openOrder(id) {
  const order=ordersCache.find(item=>item.id===id) || (await queryOrders()).find(item=>item.id===id);
  if(!order) return;
  selectedOrderId=id;
  $("order-dialog-title").textContent=`Pesanan ${order.order_code}`;
  const detail=$("order-detail-content");
  let proofHtml='<span class="muted">Belum ada bukti pembayaran.</span>';
  if(order.payment_proof_path) {
    const { data,error }=await db.storage.from("payment-proofs").createSignedUrl(order.payment_proof_path,900);
    if(!error && data?.signedUrl) proofHtml=`<a class="proof-link" href="${esc(data.signedUrl)}" target="_blank" rel="noopener">Lihat bukti pembayaran <i class="fa-solid fa-arrow-up-right-from-square"></i></a>`;
  }
  const items=order.order_items||[];
  detail.innerHTML=`<div class="detail-grid">
    <div><p>Nama pelanggan</p><strong>${esc(order.customer_name)}</strong></div><div><p>Nomor telepon</p><strong>${esc(order.phone)}</strong></div>
    <div><p>Lokasi pengambilan</p><strong>${esc(order.pickup_location)}</strong></div><div><p>Tanggal / jam ambil</p><strong>${dateText(order.pickup_date)} · ${esc(String(order.pickup_time||"").slice(0,5))}</strong></div>
    <div><p>Tanggal kembali</p><strong>${dateText(order.return_date)}</strong></div><div><p>Durasi</p><strong>${esc(order.duration_days)} hari</strong></div>
    <div><p>Alamat</p><strong>${esc(order.address)}</strong></div><div><p>Media sosial</p><strong>${esc(order.social_media||"—")}</strong></div>
    <div><p>Metode pembayaran</p><strong>${esc(order.payment_method?.toUpperCase())}</strong></div><div><p>Tagihan awal</p><strong>${money(order.payment_amount)}</strong></div>
    <div><p>Sudah diterima</p><strong>${money(order.amount_paid)}</strong></div><div><p>Sisa pembayaran</p><strong>${money(Number(order.total_amount)-Number(order.amount_paid||0))}</strong></div>
    <div class="full-width"><p>Bukti pembayaran</p>${proofHtml}</div>
    <div class="full-width"><p>Pemeriksaan stok</p><strong>${order.stock_review_required ? "Perlu pemeriksaan manual sebelum pesanan dikonfirmasi" : "Stok tercatat dan telah diperiksa sistem"}</strong></div></div>
    <div class="detail-items"><h3>Daftar alat</h3>${items.map(item=>`<div class="detail-item"><span>${esc(item.product_name)}${item.selected_size?` · Size ${esc(item.selected_size)}`:""} × ${esc(item.quantity)}</span><strong>${money(item.line_total)}</strong></div>`).join("") || '<p class="muted">Item tidak tersedia</p>'}
    <div class="detail-item"><strong>Total sewa</strong><strong>${money(order.total_amount)}</strong></div></div>`;
  $("order-status").value=order.order_status;
  $("order-payment-status").value=order.payment_status;
  $("order-amount-paid").value=Number(order.amount_paid||0);
  $("order-form-error").textContent="";
  // Permanent deletion is restricted to the owner (super_admin).
  $("delete-order-btn").classList.toggle("hidden", currentProfile?.role !== "super_admin");
  $("order-dialog").showModal();
}

function requestDeleteSelectedOrder() {
  const order=ordersCache.find(item=>item.id===selectedOrderId);
  if(!order) { toast("Pesanan tidak ditemukan. Muat ulang daftar pesanan."); return; }
  if(currentProfile?.role !== "super_admin") { toast("Hanya Super Admin yang dapat menghapus pesanan."); return; }
  $("delete-order-code-label").textContent=order.order_code;
  $("delete-order-code-input").value="";
  $("delete-order-error").textContent="";
  $("confirm-delete-order-btn").disabled=true;
  $("delete-order-dialog").showModal();
  $("delete-order-code-input").focus();
}

async function deleteSelectedOrder(event) {
  event?.preventDefault();
  const order=ordersCache.find(item=>item.id===selectedOrderId);
  if(!order) { $("delete-order-error").textContent="Pesanan tidak ditemukan. Muat ulang daftar pesanan."; return; }
  if(currentProfile?.role !== "super_admin") { $("delete-order-error").textContent="Akses ditolak. Hanya Super Admin yang dapat menghapus pesanan."; return; }
  if($("delete-order-code-input").value.trim() !== order.order_code) {
    $("delete-order-error").textContent="Kode pesanan tidak cocok. Periksa kembali kode yang diketik.";
    return;
  }

  const button=$("confirm-delete-order-btn");
  button.disabled=true;
  button.textContent="Menghapus...";
  try {
    // Remove the database record first. order_items are deleted by the FK ON DELETE CASCADE.
    const {data,error}=await db.from("orders").delete().eq("id",order.id).select("id").maybeSingle();
    if(error) throw error;
    if(!data) throw new Error("Pesanan tidak terhapus. Pastikan akun memiliki role super_admin dan kebijakan DELETE sudah dipasang.");

    // A private proof file is cleaned up only after the order deletion succeeds.
    let proofCleanupWarning="";
    if(order.payment_proof_path) {
      const {error:storageError}=await db.storage.from("payment-proofs").remove([order.payment_proof_path]);
      if(storageError) {
        console.error("Order deleted, but payment proof cleanup failed:",storageError);
        proofCleanupWarning=" Pesanan terhapus, tetapi file bukti QRIS gagal dibersihkan dari Storage; minta pemilik memeriksa bucket payment-proofs.";
      }
    }

    ordersCache=ordersCache.filter(item=>item.id!==order.id);
    selectedOrderId=null;
    $("delete-order-dialog").close();
    $("order-dialog").close();
    await Promise.all([loadDashboard(),refreshOrders()]);
    toast(`Pesanan ${order.order_code} berhasil dihapus.${proofCleanupWarning}`);
  } catch(error) {
    $("delete-order-error").textContent=error.message || "Gagal menghapus pesanan.";
  } finally {
    button.disabled=false;
    button.textContent="Hapus permanen";
  }
}

async function saveOrderChanges(event) {
  event.preventDefault(); if(!selectedOrderId) return;
  const button=$("order-form").querySelector('button[type="submit"]'); button.disabled=true;
  try {
    const order=ordersCache.find(item=>item.id===selectedOrderId);
    let amountPaid=Number($("order-amount-paid").value);
    let paymentStatus=$("order-payment-status").value;
    if(!Number.isFinite(amountPaid)||amountPaid<0||amountPaid>Number(order.total_amount)) throw new Error("Jumlah pembayaran diterima tidak valid.");
    if(paymentStatus==="paid") amountPaid=Number(order.total_amount);
    if(amountPaid>=Number(order.total_amount)) paymentStatus="paid";
    if(paymentStatus==="partially_paid" && (amountPaid<=0 || amountPaid>=Number(order.total_amount))) throw new Error("Pembayaran sebagian harus lebih dari Rp 0 dan masih di bawah total sewa.");
    const patch={order_status:$("order-status").value,payment_status:paymentStatus,amount_paid:amountPaid,updated_at:new Date().toISOString()};
    const {error}=await db.from("orders").update(patch).eq("id",selectedOrderId);
    if(error) throw error;
    $("order-dialog").close();toast("Status pesanan berhasil diperbarui.");
    await Promise.all([loadDashboard(),refreshOrders()]);
  } catch(error) { $("order-form-error").textContent=error.message; }
  finally { button.disabled=false; }
}

function renderProducts() {
  const target=$("products-table");
  if(!productsCache.length){target.innerHTML='<div class="empty-state">Belum ada produk. Tambahkan produk pertama.</div>';return;}
  target.innerHTML=`<table class="data-table"><thead><tr><th>Produk</th><th>Kategori</th><th>Harga / hari</th><th>Stok</th><th>Status</th><th>Aksi</th></tr></thead><tbody>${productsCache.map(p=>`<tr>
    <td><span class="table-primary">${esc(p.name)}</span><span class="table-secondary">${esc(p.description||"")}</span></td><td>${esc(p.category||"—")}</td><td>${money(p.price_per_day)}</td>
    <td>${p.stock_total===null?"Belum diatur":esc(p.stock_total)}</td><td><span class="status-pill ${p.is_active?"green":"red"}">${p.is_active?"Aktif":"Disembunyikan"}</span></td>
    <td><button class="action-btn" data-edit-product="${esc(p.id)}">Edit</button> <button class="action-btn" data-toggle-product="${esc(p.id)}">${p.is_active?"Arsipkan":"Aktifkan"}</button></td>
  </tr>`).join("")}</tbody></table>`;
  target.querySelectorAll("[data-edit-product]").forEach(b=>b.addEventListener("click",()=>openProductForm(b.dataset.editProduct)));
  target.querySelectorAll("[data-toggle-product]").forEach(b=>b.addEventListener("click",()=>toggleProduct(b.dataset.toggleProduct)));
}

function openProductForm(id=null) {
  const p=id?productsCache.find(x=>x.id===id):null;
  $("product-form").reset();$("product-id").value=p?.id||"";
  $("product-dialog-title").textContent=p?"Edit produk":"Tambah produk";
  $("product-name").value=p?.name||"";$("product-category").value=p?.category||"";
  $("product-price").value=p?.price_per_day??"";$("product-stock").value=p?.stock_total??"";
  $("product-description").value=p?.description||"";$("product-image-url").value=p?.image_url||"";
  $("product-has-size").checked=Boolean(p?.has_size);$("product-sizes").value=Array.isArray(p?.sizes)?p.sizes.join(", "):"";
  $("product-active").checked=p?p.is_active:true;$("sizes-field").classList.toggle("hidden",!p?.has_size);
  $("product-form-error").textContent="";$("product-dialog").showModal();
}

async function saveProduct(event) {
  event.preventDefault();const button=$("product-form").querySelector('button[type="submit"]');button.disabled=true;
  try {
    const id=$("product-id").value;const old=productsCache.find(p=>p.id===id);
    let imageUrl=$("product-image-url").value.trim()||old?.image_url||null;
    const file=$("product-image-file").files[0];
    if(file){if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>5*1024*1024)throw new Error("Gambar harus JPG, PNG, WEBP dan maksimal 5 MB.");
      const ext=file.name.split(".").pop().toLowerCase();const path=`${crypto.randomUUID()}.${ext}`;
      const {error:uploadError}=await db.storage.from("product-images").upload(path,file,{contentType:file.type});if(uploadError)throw uploadError;
      imageUrl=db.storage.from("product-images").getPublicUrl(path).data.publicUrl;
    }
    const hasSize=$("product-has-size").checked;
    const sizes=hasSize?$("product-sizes").value.split(",").map(v=>v.trim()).filter(Boolean):[];
    if(hasSize&&!sizes.length)throw new Error("Masukkan minimal satu pilihan ukuran.");
    const patch={name:$("product-name").value.trim(),category:$("product-category").value.trim()||null,price_per_day:Number($("product-price").value),stock_total:$("product-stock").value===""?null:Number($("product-stock").value),description:$("product-description").value.trim()||null,image_url:imageUrl,has_size:hasSize,sizes,is_active:$("product-active").checked,updated_at:new Date().toISOString()};
    const query=id?db.from("products").update(patch).eq("id",id):db.from("products").insert(patch);
    const {error}=await query;if(error)throw error;
    $("product-dialog").close();toast("Produk berhasil disimpan.");await loadProducts();renderProducts();await loadDashboard();
  } catch(error){$("product-form-error").textContent=error.message||"Gagal menyimpan produk.";}
  finally{button.disabled=false;}
}
async function toggleProduct(id) {
  const p=productsCache.find(x=>x.id===id);if(!p)return;
  const {error}=await db.from("products").update({is_active:!p.is_active,updated_at:new Date().toISOString()}).eq("id",id);
  if(error){toast(error.message);return;}toast(p.is_active?"Produk diarsipkan.":"Produk diaktifkan.");await loadProducts();renderProducts();await loadDashboard();
}

async function loadAdmins() {
  const {data,error}=await db.from("profiles").select("id,full_name,email,role,created_at").in("role",["admin","super_admin"]).order("created_at",{ascending:true});
  if(error)throw error;
  $("admins-table").innerHTML=data.length?`<table class="data-table"><thead><tr><th>Nama</th><th>Email</th><th>Hak akses</th><th>Terdaftar</th></tr></thead><tbody>${data.map(p=>`<tr><td class="table-primary">${esc(p.full_name||"—")}</td><td>${esc(p.email||"—")}</td><td><span class="status-pill ${p.role==="super_admin"?"green":""}">${p.role==="super_admin"?"Pemilik / Super Admin":"Admin"}</span></td><td>${dateTimeText(p.created_at)}</td></tr>`).join("")}</tbody></table>`:'<div class="empty-state">Belum ada akun admin yang terdaftar.</div>';
}
async function inviteAdmin(event) {
  event.preventDefault();const button=$("invite-form").querySelector('button[type="submit"]');button.disabled=true;
  try {
    const {data,error}=await db.functions.invoke("admin-invite",{body:{email:$("invite-email").value.trim(),full_name:$("invite-name").value.trim()}});
    if(error)throw error;if(data?.error)throw new Error(data.error);
    $("invite-dialog").close();$("invite-form").reset();toast("Undangan admin berhasil dikirim.");await loadAdmins();
  }catch(error){$("invite-error").textContent=error.message||"Gagal mengirim undangan. Pastikan Edge Function admin-invite sudah di-deploy.";}
  finally{button.disabled=false;}
}

async function loadSettings() {
  const {data,error}=await db.from("store_settings").select("*").eq("id",1).maybeSingle();
  if(error){toast(`Gagal memuat pengaturan: ${error.message}`);return;}
  if(!data)return;
  $("settings-qris-instructions").value=data.qris_instructions||"";$("settings-qris-percent").value=data.qris_dp_percent??50;
  if(data.qris_image_url){$("settings-qris-preview").src=data.qris_image_url;$("settings-qris-preview").classList.remove("hidden");$("settings-qris-empty").classList.add("hidden");}
}
async function saveSettings(event) {
  event.preventDefault();const button=$("settings-form").querySelector('button[type="submit"]');button.disabled=true;$("settings-message").textContent="Menyimpan...";
  try {
    let imageUrl=$("settings-qris-preview").getAttribute("src")||null;
    const file=$("settings-qris-file").files[0];
    if(file){if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>5*1024*1024)throw new Error("Gambar QRIS harus JPG, PNG, WEBP dan maksimal 5 MB.");
      const ext=file.name.split(".").pop().toLowerCase();const path=`qris-${Date.now()}.${ext}`;
      const {error}=await db.storage.from("qris-codes").upload(path,file,{contentType:file.type});if(error)throw error;
      imageUrl=db.storage.from("qris-codes").getPublicUrl(path).data.publicUrl;
    }
    const percent=Number($("settings-qris-percent").value);if(percent<1||percent>100)throw new Error("Persentase DP harus antara 1 sampai 100.");
    const {error}=await db.from("store_settings").upsert({id:1,qris_image_url:imageUrl,qris_instructions:$("settings-qris-instructions").value.trim(),qris_dp_percent:percent,updated_at:new Date().toISOString()});if(error)throw error;
    if(imageUrl){$("settings-qris-preview").src=imageUrl;$("settings-qris-preview").classList.remove("hidden");$("settings-qris-empty").classList.add("hidden");}
    $("settings-message").textContent="Pengaturan berhasil disimpan.";toast("Pengaturan toko diperbarui.");
  }catch(error){$("settings-message").textContent=error.message;}
  finally{button.disabled=false;}
}

function switchPage(page) {
  const titles={dashboard:"Dashboard",orders:"Pesanan",products:"Produk",admins:"Admin",settings:"Pengaturan"};
  Object.keys(titles).forEach(key=>$("page-"+key).classList.toggle("hidden",key!==page));
  document.querySelectorAll(".nav-item").forEach(b=>b.classList.toggle("active",b.dataset.page===page));
  $("page-title").textContent=titles[page]||"Dashboard";
  if(page==="orders")refreshOrders();if(page==="products")loadProducts().then(renderProducts).catch(e=>toast(e.message));if(page==="admins")loadAdmins().catch(e=>toast(e.message));if(page==="settings")loadSettings();
}

document.addEventListener("DOMContentLoaded",()=>{
  $("login-form").addEventListener("submit",async e=>{e.preventDefault();$("login-error").textContent="";const btn=$("login-form").querySelector("button");btn.disabled=true;
    try{const {error}=await db.auth.signInWithPassword({email:$("login-email").value.trim(),password:$("login-password").value});if(error)throw error;}catch(error){$("login-error").textContent=error.message;}finally{btn.disabled=false;}});
  $("denied-signout").addEventListener("click",signOut);$("signout-btn").addEventListener("click",signOut);
  document.querySelectorAll(".nav-item").forEach(b=>b.addEventListener("click",()=>switchPage(b.dataset.page)));
  document.querySelectorAll("[data-goto]").forEach(b=>b.addEventListener("click",()=>switchPage(b.dataset.goto)));
  document.querySelectorAll("[data-close]").forEach(b=>b.addEventListener("click",()=>$(b.dataset.close).close()));
  $("refresh-dashboard").addEventListener("click",loadDashboard);$("refresh-orders").addEventListener("click",refreshOrders);
  $("order-search").addEventListener("input",refreshOrders);$("order-filter").addEventListener("change",refreshOrders);
  $("add-product-btn").addEventListener("click",()=>openProductForm());$("product-form").addEventListener("submit",saveProduct);
  $("product-has-size").addEventListener("change",e=>$("sizes-field").classList.toggle("hidden",!e.target.checked));
  $("order-form").addEventListener("submit",saveOrderChanges);$("delete-order-btn").addEventListener("click",requestDeleteSelectedOrder);$("delete-order-confirm-form").addEventListener("submit",deleteSelectedOrder);$("delete-order-code-input").addEventListener("input",()=>{const order=ordersCache.find(item=>item.id===selectedOrderId);$("confirm-delete-order-btn").disabled=!order||$("delete-order-code-input").value.trim()!==order.order_code;});$("invite-admin-btn").addEventListener("click",()=>$("invite-dialog").showModal());$("invite-form").addEventListener("submit",inviteAdmin);$("settings-form").addEventListener("submit",saveSettings);
  initialize().catch(error=>{$("login-error").textContent=error.message;showOnly("login-view");});
});
