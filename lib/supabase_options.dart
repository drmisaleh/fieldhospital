// Phase 4: Supabase project connection constants, mirroring the pattern
// firebase_options.dart already uses for Firebase's config. The anon key is
// designed to be public/client-embedded (protected by RLS, not secrecy) —
// same trust model as Firebase's apiKey already committed in
// firebase_options.dart. Never put the service_role key here.
//
// Project: FieldHospital (ref isfkngmyywqzephvfqxt, Singapore region).
//
// A build can point elsewhere — the local stack on a laptop, reached by
// tablets on the same Wi-Fi — with
// `--dart-define-from-file=local_lan.env` (SUPABASE_URL, SUPABASE_ANON_KEY).
const String supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://isfkngmyywqzephvfqxt.supabase.co',
);
const String supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue:
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImlzZmtuZ215eXdxemVwaHZmcXh0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODczNjI0MzMsImV4cCI6MjEwMjkzODQzM30.ro_CciD29_4O6QabyrFZtlUbe5Uih4DNVvyQ8q-Lyc4',
);
