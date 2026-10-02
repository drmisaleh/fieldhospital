-- Each person's text size, as a multiplier on their device's own text size:
-- 1.00 is 100%. The app offers 1.0, 1.1, 1.25, 1.4, 1.6, 1.8 and 2.0
-- (AppTextScale.options) and caps the product with the platform's at 2.0,
-- the largest size its layouts are built for.
--
-- A profile column rather than a device setting because it is about the
-- person's eyes: it follows them to any device, including a shared ward
-- tablet after a badge switch. Written by the person themself through the
-- existing profiles_update policy (auth.uid() = id); the role-change trigger
-- does not look at it.

alter table public.profiles
  add column if not exists text_scale numeric(3, 2) not null default 1.00;

alter table public.profiles
  drop constraint if exists profiles_text_scale_range;

alter table public.profiles
  add constraint profiles_text_scale_range
  check (text_scale between 1.00 and 2.00);

comment on column public.profiles.text_scale is
  'Text size multiplier the user picked (1.00 = 100%), applied on top of the platform text size; app caps the product at 2.0.';
