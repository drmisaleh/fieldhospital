// Phase 4: Supabase project connection constants, mirroring the pattern
// firebase_options.dart already uses for Firebase's config. The anon key is
// designed to be public/client-embedded (protected by RLS, not secrecy) —
// same trust model as Firebase's apiKey already committed in
// firebase_options.dart. Never put the service_role key here.
//
// Project: FieldHospital (ref isfkngmyywqzephvfqxt, Singapore region).
const String supabaseUrl = 'https://isfkngmyywqzephvfqxt.supabase.co';
const String supabaseAnonKey =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImlzZmtuZ215eXdxemVwaHZmcXh0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODczNjI0MzMsImV4cCI6MjEwMjkzODQzM30.ro_CciD29_4O6QabyrFZtlUbe5Uih4DNVvyQ8q-Lyc4';
