// Supabase connection constants, mirroring the pattern firebase_options.dart
// already uses for Firebase's config. The anon key is designed to be
// public/client-embedded (protected by RLS, not secrecy). Never put the
// service_role key here.
//
// The backend is the local Supabase stack (`supabase start` on the hospital
// laptop). The defaults reach it from the same machine: macOS, the iOS
// simulator, a web build on localhost. The key is the local stack's standard
// anon key, the same on every `supabase start`. The hosted project
// (isfkngmyywqzephvfqxt) was retired on 2026-10-06.
//
// Phones and tablets on the same Wi-Fi reach the laptop through Caddy with
// `--dart-define-from-file=local_lan.env` (SUPABASE_URL, SUPABASE_ANON_KEY).
const String supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'http://127.0.0.1:54321',
);
const String supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue:
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0',
);
