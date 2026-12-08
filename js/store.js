/* Svastha Outdoor - storefront and checkout */
const FALLBACK_PRODUCTS = [
    { id: "local-1", name: "Paket Tektok", price_per_day: 50000, image_url: "img/pakettektok.jpeg", description: "Sepatu + Hydropack + Headlamp + Tracking Pole", has_size: true, sizes: [37,38,39,40,41,42,43], category: "Paket" },
    { id: "local-2", name: "Sepatu Rubtrack", price_per_day: 30000, image_url: "img/sepatuu.jpg", description: "Anti slip & kuat", has_size: true, sizes: [37,38,39,40,41,42,43], category: "Alas kaki" },
    { id: "local-3", name: "Consina Venial 30L", price_per_day: 50000, image_url: "img/Daypackconsina.jpg", description: "Carrier 30L", has_size: false, sizes: [], category: "Tas" },
    { id: "local-4", name: "Hydropack Boogaaboo", price_per_day: 15000, image_url: "img/hydropackk.jpg", description: "Tas air minum mendaki", has_size: false, sizes: [], category: "Aksesori" },
    { id: "local-5", name: "Tracking Pole", price_per_day: 10000, image_url: "img/trackingpole.jpg", description: "Alumunium alloy", has_size: false, sizes: [], category: "Aksesori" },
    { id: "local-6", name: "Nesting + Kompor", price_per_day: 25000, image_url: "img/nesting.jpeg", description: "Set masak outdoor", has_size: false, sizes: [], category: "Peralatan masak" },
    { id: "local-7", name: "Jaket Gunung", price_per_day: 30000, image_url: "https://images.tokopedia.net/img/cache/500-square/aphluv/1997/1/1/5f5836bc25b44f6a9d19688b2151a23f~.jpeg", description: "Windproof & waterproof", has_size: false, sizes: [], category: "Pakaian" },
    { id: "local-8", name: "Headlamp LED", price_per_day: 5000, image_url: "img/headlamp.jpg", description: "Senter kepala sangat terang", has_size: false, sizes: [], category: "Penerangan" },
    { id: "local-9", name: "Burung Murai", price_per_day: 5000, image_url: "img/headlamp.jpg", description: "Senter kepala sangat terang", has_size: false, sizes: [], category: "Lainnya" }
];

let cart = [];
let supabaseClient = null;
let storeSettings = { qris_image_url: null, qris_instructions: "DP minimal 50% dari total sewa.", qris_dp_percent: 50 };
let activeProducts = [...FALLBACK_PRODUCTS];

const config = window.SVASTHA_CONFIG || {};
const whatsappNumber = String(config.whatsappNumber || "6285835484908").replace(/\D/g, "");
const chatAdminLink = document.getElementById("chat-admin-link");
if (chatAdminLink && whatsappNumber) chatAdminLink.href = `https://wa.me/${whatsappNumber}`;
const backendReady = Boolean(config.supabaseUrl && config.supabaseAnonKey && window.supabase);
if (backendReady) {
    supabaseClient = window.supabase.createClient(config.supabaseUrl, config.supabaseAnonKey);
}

function escapeHtml(value) {
    return String(value ?? "").replace(/[&<>"']/g, char => ({
        "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
    })[char]);
}
function formatRupiah(value) {
    return new Intl.NumberFormat("id-ID", { style: "currency", currency: "IDR", maximumFractionDigits: 0 }).format(Number(value) || 0);
}
function selectedPaymentMethod() {
    return document.querySelector('input[name="payment-method"]:checked')?.value || "qris";
}

async function loadStoreData() {
    if (backendReady) {
        const [productsResult, settingsResult] = await Promise.all([
            supabaseClient.from("products").select("id,name,description,price_per_day,image_url,has_size,sizes,category,stock_total,is_active").eq("is_active", true).order("created_at", { ascending: true }),
            supabaseClient.from("store_settings").select("qris_image_url,qris_instructions,qris_dp_percent").eq("id", 1).maybeSingle()
        ]);
        if (!productsResult.error) {
            activeProducts = productsResult.data || [];
        } else if (productsResult.error) {
            console.warn("Tidak dapat memuat katalog Supabase:", productsResult.error.message);
        }
        if (!settingsResult.error && settingsResult.data) storeSettings = { ...storeSettings, ...settingsResult.data };
    }
    if (!storeSettings.qris_image_url) {
        const cashChoice = document.querySelector('input[name="payment-method"][value="cash"]');
        if (cashChoice) cashChoice.checked = true;
    }
    renderProducts();
    updatePaymentMethod();
}

function renderProducts() {
    const grid = document.getElementById("product-grid");
    grid.innerHTML = activeProducts.map(product => {
        const productId = escapeHtml(product.id);
        const sizes = Array.isArray(product.sizes) ? product.sizes : [];
        const stockLabel = product.stock_total === null ? "Konfirmasi" : Number(product.stock_total) <= 0 ? "Habis" : "Ready";
        const outOfStock = product.stock_total !== null && Number(product.stock_total) <= 0;
        const sizeSelector = product.has_size
            ? `<select id="size-${productId}" class="mb-4 w-full p-2.5 text-xs border border-gray-100 rounded-xl bg-gray-50 outline-none focus:ring-1 focus:ring-green-500 cursor-pointer">
                <option value="">Pilih Ukuran</option>${sizes.map(size => `<option value="${escapeHtml(size)}">Size ${escapeHtml(size)}</option>`).join("")}
               </select>`
            : '<div class="mb-4 h-[38px]"></div>';
        return `<article class="bg-white p-3 rounded-3xl border border-gray-100 shadow-sm flex flex-col product-card transition-all duration-300">
            <div class="relative overflow-hidden rounded-2xl h-44 mb-4 bg-gray-100">
                <img src="${escapeHtml(product.image_url || "img/camp.jpeg")}" alt="${escapeHtml(product.name)}" loading="lazy" class="w-full h-full object-cover transition-transform duration-700">
                <span class="absolute top-3 right-3 bg-white/90 backdrop-blur px-2 py-1 rounded-lg text-[10px] font-bold shadow-sm">${stockLabel}</span>
            </div>
            <h3 class="font-bold text-gray-800 text-sm mb-1 px-1">${escapeHtml(product.name)}</h3>
            <p class="text-[11px] text-gray-400 mb-4 px-1 leading-relaxed">${escapeHtml(product.description || "Peralatan outdoor")}</p>
            ${sizeSelector}
            <div class="mt-auto flex items-center justify-between p-1">
                <div><span class="text-[9px] text-gray-400 block font-bold uppercase tracking-tighter">Harga /Hari</span>
                <span class="font-extrabold text-green-700 text-base italic">${formatRupiah(product.price_per_day)}</span></div>
                <button type="button" ${outOfStock ? "disabled" : ""} onclick="addToCart('${productId}')" class="bg-green-700 text-white w-10 h-10 rounded-2xl hover:bg-orange-500 transition-all shadow-lg shadow-green-100 active:scale-90 disabled:opacity-40 disabled:cursor-not-allowed" aria-label="Tambah ${escapeHtml(product.name)} ke keranjang"><i class="fa-solid fa-plus text-xs"></i></button>
            </div>
        </article>`;
    }).join("");
}

function toggleCart(forceOpen) {
    const drawer = document.getElementById("cart-drawer");
    const overlay = document.getElementById("overlay");
    const shouldOpen = typeof forceOpen === "boolean" ? forceOpen : drawer.classList.contains("translate-x-full");
    drawer.classList.toggle("translate-x-full", !shouldOpen);
    overlay.classList.toggle("hidden", !shouldOpen);
}

function addToCart(id) {
    const product = activeProducts.find(item => String(item.id) === String(id));
    if (!product) return;
    let selectedSize = "";
    if (product.has_size) {
        selectedSize = document.getElementById(`size-${id}`)?.value || "";
        if (!selectedSize) return alert("Silakan pilih ukuran terlebih dahulu!");
    }
    cart.push({ ...product, selectedSize });
    updateCart();
    const button = [...document.querySelectorAll("#product-grid button")].find(el => el.getAttribute("onclick") === `addToCart('${id}')`);
    if (button) {
        const original = button.innerHTML;
        button.innerHTML = '<i class="fa-solid fa-check text-xs"></i>';
        button.classList.replace("bg-green-700", "bg-orange-500");
        setTimeout(() => { button.innerHTML = original; button.classList.replace("bg-orange-500", "bg-green-700"); }, 900);
    }
}

function removeFromCart(index) {
    cart.splice(index, 1);
    updateCart();
}

function cartTotal() {
    const duration = Math.max(1, parseInt(document.getElementById("durasi").value, 10) || 1);
    return cart.reduce((sum, item) => sum + Number(item.price_per_day || 0), 0) * duration;
}

function updateCart() {
    document.getElementById("cart-count").innerText = cart.length;
    const container = document.getElementById("cart-items");
    if (!cart.length) {
        container.innerHTML = '<p class="text-center text-gray-400 text-sm py-10">Keranjang masih kosong...</p>';
        document.getElementById("cart-total").innerText = formatRupiah(0);
        return;
    }
    container.innerHTML = cart.map((item, index) => `<div class="flex items-center gap-4 bg-gray-50 p-4 rounded-3xl border border-gray-100 transition-all hover:bg-white hover:shadow-sm">
        <img src="${escapeHtml(item.image_url || "img/camp.jpeg")}" alt="" class="w-14 h-14 object-cover rounded-2xl shadow-sm border border-white">
        <div class="flex-1 min-w-0"><h4 class="font-bold text-sm text-gray-800">${escapeHtml(item.name)}</h4>
        <p class="text-[10px] text-gray-400 font-bold uppercase">${item.selectedSize ? `Ukuran: ${escapeHtml(item.selectedSize)}` : "Outdoor Gear"}</p>
        <p class="text-xs font-extrabold text-green-700">${formatRupiah(item.price_per_day)} / hari</p></div>
        <button type="button" onclick="removeFromCart(${index})" class="text-gray-300 hover:text-red-500 p-2 transition" aria-label="Hapus ${escapeHtml(item.name)}"><i class="fa-solid fa-trash-can text-sm"></i></button>
    </div>`).join("");
    document.getElementById("cart-total").innerText = formatRupiah(cartTotal());
}

function updatePaymentMethod() {
    const qris = selectedPaymentMethod() === "qris";
    document.getElementById("qris-payment-panel").classList.toggle("hidden", !qris);
    document.getElementById("cash-payment-note").classList.toggle("hidden", qris);
    const qrisImage = document.getElementById("qris-image");
    const placeholder = document.getElementById("qris-placeholder");
    if (storeSettings.qris_image_url) {
        qrisImage.src = storeSettings.qris_image_url;
        qrisImage.classList.remove("hidden");
        placeholder.classList.add("hidden");
    } else {
        qrisImage.classList.add("hidden");
        placeholder.classList.remove("hidden");
    }
    const percent = Number(storeSettings.qris_dp_percent || 50);
    document.getElementById("qris-instructions").innerText = `${storeSettings.qris_instructions || ""} Minimal pembayaran saat booking ${percent}% (${formatRupiah(cartTotal() * percent / 100)}). Unggah bukti pembayaran setelah transfer.`;
}

function validateCheckout() {
    const required = ["nama", "telepon", "lokasi", "tgl-ambil", "jam-ambil", "durasi", "alamat"];
    for (const id of required) {
        const input = document.getElementById(id);
        if (!input.value.trim()) { input.focus(); alert("Mohon lengkapi seluruh data penyewaan."); return false; }
    }
    if (!cart.length) { alert("Keranjang masih kosong. Pilih minimal satu alat."); return false; }
    const date = document.getElementById("tgl-ambil").value;
    const today = new Date(); today.setHours(0,0,0,0);
    if (new Date(`${date}T00:00:00`) < today) { alert("Tanggal pengambilan tidak boleh di masa lalu."); return false; }
    const duration = Number(document.getElementById("durasi").value);
    if (!Number.isInteger(duration) || duration < 1 || duration > 60) { alert("Durasi sewa harus antara 1 sampai 60 hari."); return false; }
    if (!backendReady) { alert("Pemesanan online belum aktif. Admin perlu mengisi konfigurasi Supabase pada js/config.js terlebih dahulu."); return false; }
    if (selectedPaymentMethod() === "qris") {
        if (!storeSettings.qris_image_url) { alert("QRIS belum dikonfigurasi. Silakan pilih pembayaran Cash atau hubungi admin."); return false; }
        const proof = document.getElementById("payment-proof").files[0];
        if (!proof) { alert("Silakan unggah bukti pembayaran QRIS."); return false; }
        const allowed = ["image/jpeg", "image/png", "image/webp", "application/pdf"];
        if (!allowed.includes(proof.type) || proof.size > 5 * 1024 * 1024) { alert("File harus JPG, PNG, WEBP atau PDF dan maksimal 5 MB."); return false; }
    }
    return true;
}

async function submitOrder() {
    if (!validateCheckout()) return;
    const button = document.getElementById("checkout-button");
    const previousHtml = button.innerHTML;
    button.disabled = true;
    button.innerHTML = '<i class="fa-solid fa-spinner fa-spin"></i> Menyimpan pesanan...';
    try {
        const paymentMethod = selectedPaymentMethod();
        const items = cart.map(item => ({ product_id: item.id, quantity: 1, selected_size: item.selectedSize || null }));
        const payload = {
            p_customer_name: document.getElementById("nama").value.trim(),
            p_phone: document.getElementById("telepon").value.trim(),
            p_social_media: document.getElementById("sosmed").value.trim() || null,
            p_pickup_location: document.getElementById("lokasi").value,
            p_pickup_date: document.getElementById("tgl-ambil").value,
            p_pickup_time: document.getElementById("jam-ambil").value,
            p_duration_days: Number(document.getElementById("durasi").value),
            p_address: document.getElementById("alamat").value.trim(),
            p_payment_method: paymentMethod,
            p_items: items
        };
        const { data: order, error } = await supabaseClient.rpc("create_public_order", payload);
        if (error) throw error;
        let proofSaved = false;
        if (paymentMethod === "qris") {
            const file = document.getElementById("payment-proof").files[0];
            const safeName = file.name.toLowerCase().replace(/[^a-z0-9._-]/g, "-").slice(-80);
            const storagePath = `${order.order_id}/${Date.now()}-${safeName}`;
            const { error: uploadError } = await supabaseClient.storage.from("payment-proofs").upload(storagePath, file, { upsert: false, contentType: file.type });
            if (uploadError) throw new Error(`Pesanan ${order.order_code} tersimpan, tetapi bukti pembayaran gagal diunggah: ${uploadError.message}. Hubungi admin dan sertakan kode pesanan.`);
            const { error: attachError } = await supabaseClient.rpc("attach_payment_proof", { p_order_id: order.order_id, p_storage_path: storagePath });
            if (attachError) throw new Error(`Pesanan ${order.order_code} tersimpan dan file terunggah, tetapi status bukti belum tercatat: ${attachError.message}. Hubungi admin dengan kode pesanan.`);
            proofSaved = true;
        }
        const note = paymentMethod === "qris" ? (proofSaved ? "Bukti QRIS berhasil dikirim dan menunggu verifikasi admin." : "Menunggu verifikasi admin.") : "Silakan lakukan pembayaran tunai saat pengambilan alat.";
        alert(`Pesanan berhasil dibuat!\nKode pesanan: ${order.order_code}\nTotal sewa: ${formatRupiah(order.total_amount)}\n${paymentMethod === "qris" ? `DP: ${formatRupiah(order.payment_amount)}\n` : "Pembayaran: Cash saat pengambilan\n"}${note}`);
        cart = [];
        updateCart();
        ["nama", "telepon", "alamat", "sosmed", "payment-proof"].forEach(id => { const el = document.getElementById(id); if (el) el.value = ""; });
        toggleCart(false);
    } catch (error) {
        console.error("Checkout error:", error);
        alert(error.message || "Pesanan belum berhasil disimpan. Silakan coba kembali.");
    } finally {
        button.disabled = false;
        button.innerHTML = previousHtml;
    }
}

// Expose functions called by existing inline controls.
Object.assign(window, { toggleCart, addToCart, removeFromCart, updateCart, updatePaymentMethod, submitOrder });

document.getElementById("durasi").addEventListener("input", () => { updateCart(); updatePaymentMethod(); });
const footerYearElement = document.getElementById("footer-year");
if (footerYearElement) footerYearElement.textContent = new Date().getFullYear();
const pickupDate = document.getElementById("tgl-ambil");
const localToday = new Date();
pickupDate.min = `${localToday.getFullYear()}-${String(localToday.getMonth()+1).padStart(2,"0")}-${String(localToday.getDate()).padStart(2,"0")}`;
loadStoreData().catch(error => { console.error(error); renderProducts(); updatePaymentMethod(); });
