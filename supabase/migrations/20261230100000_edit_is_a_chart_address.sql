-- An existing visit's form lives at /encounters/:id/edit, beside the chart's
-- tabs. A composed module's page is /encounters/:id/<key>, so `edit` can no
-- longer name a module: the route is declared first and would hide it.
-- Mirrors ClinicalModule.reservedKeys.

alter table public.clinical_modules
  drop constraint if exists clinical_modules_key_not_a_route;
alter table public.clinical_modules
  add constraint clinical_modules_key_not_a_route check (key <> all (array[
    'overview', 'timeline', 'notes', 'charts', 'medications', 'diagnoses',
    'orders', 'disposition', 'stoma', 'stump', 'physio', 'ortho',
    'vital', 'anthropometric', 'plan', 'order', 'module', 'new', 'edit'
  ]));
