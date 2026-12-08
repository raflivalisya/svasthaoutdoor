// Vercel Serverless Function: exposes only public frontend configuration.
// Never add SUPABASE_SERVICE_ROLE_KEY to this response.
module.exports = (req, res) => {
  const publicConfig = {
    supabaseUrl: process.env.SUPABASE_URL || "",
    supabaseAnonKey: process.env.SUPABASE_ANON_KEY || "",
    whatsappNumber: process.env.WHATSAPP_NUMBER || "6285835484908"
  };
  res.setHeader("Content-Type", "application/javascript; charset=utf-8");
  res.setHeader("Cache-Control", "no-store, max-age=0");
  res.status(200).send(`window.SVASTHA_CONFIG = ${JSON.stringify(publicConfig)};`);
};
