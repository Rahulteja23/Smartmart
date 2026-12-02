import { createClient } from '@supabase/supabase-js';
import { z } from 'zod';
const schema = z.object({ url: z.string().url(), key: z.string().min(1) });
const config = schema.safeParse({url: import.meta.env.VITE_SUPABASE_URL, key: import.meta.env.VITE_SUPABASE_ANON_KEY});
export const supabase = config.success ? createClient(config.data.url, config.data.key, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } }) : null;
export const isSupabaseConfigured = supabase !== null;
// Configuration is not evidence of connectivity. Access is fetched using current_access().
