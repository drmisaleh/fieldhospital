-- Migration: 20261224300003_an_older_imaging_order_is_read_by_its_name.sql
-- Description: An imaging order from before the catalogue is read by its
-- modality and its site together.
--
-- imaging_performer() (20261224300001) read only details.modality. The ER
-- presets wrote modality "Emergency Imaging" and the study in the site -
-- "eFAST Ultrasound Bedside" - so an eFAST asked of the radiographers read
-- as theirs. The app reads the two together
-- (RadiologyActionOrder._performerByModality); so does this.

create or replace function public.imaging_performer(p_details jsonb)
returns text
language sql
immutable
set search_path = public
as $fn$
  select coalesce(
    nullif(p_details ->> 'performedBy', ''),
    case
      when lower(coalesce(p_details ->> 'modality', '') || ' ' || coalesce(p_details ->> 'bodySite', ''))
           ~ '(ultrasound|fast|doppler|echo)'
        then 'clinician'
      else 'radiographer'
    end
  );
$fn$;

comment on function public.imaging_performer(jsonb) is
  'Who performs an imaging order: radiographer or clinician (a doctor).';
