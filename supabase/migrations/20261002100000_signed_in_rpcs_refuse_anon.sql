-- =============================================================================
-- Functions meant for signed-in staff refuse the anon role
-- =============================================================================
-- Supabase's default privileges grant EXECUTE on every function created in
-- public to anon, authenticated and service_role, each by name. The
-- migrations below meant these functions for signed-in staff: each revokes
-- them from public and grants authenticated. But `revoke ... from public`
-- takes away only what public was given; anon's own grant survives, so a
-- request carrying nothing but the anon key could still call them. Found on
-- popular_personal_words (20261001100000), which returned an empty list to
-- anon rather than refusing it.
--
-- The badge and credential functions (20260912500000) and the allergy
-- record's internal helpers (20260928100000) already name anon when they
-- revoke, and are not repeated here. execute_disposition_order was
-- retired in 20260911020000.
--
-- test/rpc_anon_grants_test.dart holds future migrations to the same rule:
-- a function revoked from public is revoked from anon too.

revoke execute on function public.add_note_addendum(uuid, text, jsonb) from anon;
revoke execute on function public.create_clinical_plan(jsonb, jsonb, jsonb) from anon;
revoke execute on function public.dispatch_disposition_order(uuid) from anon;
revoke execute on function public.mark_note_entered_in_error(uuid, text) from anon;
revoke execute on function public.ordered_disposition(jsonb) from anon;
revoke execute on function public.popular_personal_words(int) from anon;
revoke execute on function public.post_theatre_fluid_balance(uuid, boolean) from anon;
revoke execute on function public.revert_encounter_discharge(uuid) from anon;
revoke execute on function public.set_drug_product_allergens(uuid, text[]) from anon;
revoke execute on function public.sign_clinical_note(uuid) from anon;
revoke execute on function public.cosign_clinical_note(uuid) from anon;

notify pgrst, 'reload schema';
