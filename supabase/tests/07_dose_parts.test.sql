-- A dose as written is read whole, with a decimal comma or a point, for PRN
-- totals and daily ceilings (20261225400001).
begin;
select plan(9);
select is((select amount from public._dose_parts('2,5', 'mg')), 2.5, 'a decimal comma');
select is((select amount from public._dose_parts(',5', null)), 0.5, 'a leading decimal comma');
select is((select amount from public._dose_parts('2.5', 'mg')), 2.5, 'a decimal point');
select is((select amount from public._dose_parts('1,000 units', null)), 1000::numeric, 'commas grouping thousands');
select is((select amount from public._dose_parts('1,250 g', null)), 1250::numeric, 'three digits after a comma: the larger reading');
select is((select unit from public._dose_parts('2,5 mg', null)), 'mg', 'the unit after it');
select is((select unit from public._dose_parts('10', null)), null, 'a bare number has no unit');
select is((select amount from public._dose_parts('10', null)), 10::numeric, 'and is read whole');
select is((select amount from public._dose_parts('abc', 'mg')), null, 'no number, no amount');
select * from finish();
rollback;
