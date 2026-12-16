// Christmas Unboxed backend scaffold. All secrets stay in Supabase Function Secrets.
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const headers={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status,headers});
Deno.serve(async req=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers});
 if(req.method!=="POST")return reply({error:"Method not allowed"},405);
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!key)return reply({error:"Server is not configured"},503);
 // Service-role client is server-only. Do not expose this key to the browser.
 const _supabase=createClient(url,key,{auth:{persistSession:false}});
 const body=await req.json().catch(()=>null);
 if(!body||typeof body.action!=="string")return reply({error:"Invalid request"},400);
 // Intentionally fail closed until card verification, gift-scoped authorization,
 // share-token hashing/revocation, upload validation and signed URLs are implemented.
 return reply({error:"Backend scaffold only; no gift operation is enabled.",configured:true},501);
});
