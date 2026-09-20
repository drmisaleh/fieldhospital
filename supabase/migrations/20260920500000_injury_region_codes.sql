-- Give stored body-map findings a stable region code.
--
-- Until now the region was the display string the map happened to use
-- ('Right Post. Arm'), so rewording a label orphaned every record stored
-- against it. The codes come from lib/data/models/body_region.dart, which is
-- generated from the interactive body SVG, and are the vocabulary both rapid
-- intake (coarse zones) and detailed documentation (fine regions) record in.
--
-- The element shape gains three optional keys: regionCode, and — for
-- documentation done once the patient is stable — point and area. Readers
-- written before this migration ignore keys they do not know, so nothing
-- has to be deployed in lockstep.

comment on column public.encounters.anatomical_injuries is
  'MCI body-map findings: [{"bodyRegion": text, "regionCode": text, "isPosterior": bool, "finding": text, "point": {"x": num, "y": num}, "area": {"outline": [...], "coverage": {code: num}}}]. Null = never recorded, [] = none found. regionCode is the stable identifier; bodyRegion is the label as first written. Coordinates are normalised 0..1 to the figure box.';

do $$
declare
  -- Region names written by the body map that preceded the SVG vocabulary.
  -- An old region that genuinely spanned several new ones maps to the coarse
  -- zone rather than guessing a fine region. Mirrors BodyRegions.legacyNames.
  v_map jsonb := jsonb_build_object(
    'Head',              'anterior.head.center',
    'Face / Neck',       'anterior.neck.center',
    'Chest',             'anterior.chest.center',
    'Abdomen',           'anterior.abdomen.center',
    'Pelvis',            'anterior.pelvis.center',
    'Right Arm',         'zone.anterior.upper_limb.right',
    'Left Arm',          'zone.anterior.upper_limb.left',
    'Right Leg',         'zone.anterior.lower_limb.right',
    'Left Leg',          'zone.anterior.lower_limb.left',
    'Occiput / Neck',    'zone.posterior.head_neck.center',
    'Upper Back',        'posterior.upper_back.center',
    'Lower Back',        'posterior.lower_back.center',
    'Buttocks',          'posterior.gluteal.center',
    'Right Post. Arm',   'zone.posterior.upper_limb.right',
    'Left Post. Arm',    'zone.posterior.upper_limb.left',
    'Right Post. Leg',   'zone.posterior.lower_limb.right',
    'Left Post. Leg',    'zone.posterior.lower_limb.left'
  );
  v_updated int;
begin
  with recoded as (
    select e.id,
           jsonb_agg(
             case
               -- Already coded, or a region the old map never named
               -- ('General'): leave the element exactly as it is.
               when elem ? 'regionCode' then elem
               when v_map ? (elem->>'bodyRegion')
                 then elem || jsonb_build_object(
                        'regionCode', v_map->>(elem->>'bodyRegion'))
               else elem
             end
             order by ord
           ) as injuries
      from public.encounters e
      cross join lateral jsonb_array_elements(e.anatomical_injuries)
             with ordinality as t(elem, ord)
     where e.anatomical_injuries is not null
       and jsonb_typeof(e.anatomical_injuries) = 'array'
       and jsonb_array_length(e.anatomical_injuries) > 0
     group by e.id
  )
  update public.encounters e
     set anatomical_injuries = r.injuries
    from recoded r
   where r.id = e.id
     and r.injuries is distinct from e.anatomical_injuries;

  get diagnostics v_updated = row_count;
  raise notice 'injury region codes: % encounters updated', v_updated;
end $$;
