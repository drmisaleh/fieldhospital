-- A prescriber or nurse who goes ahead with a drug the patient's allergy
-- record matches has to say why, and that reason belongs on the order's
-- action trail next to the PRN and hold overrides it already keeps.
alter type public.medication_order_action_type add value if not exists 'allergyOverride';
