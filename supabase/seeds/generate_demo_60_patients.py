#!/usr/bin/env python3
"""Writes demo_60_patients.sql and remove_demo_60_patients.sql beside it: 60 demo patients across the
five service lines, 2-3 encounters each, 30 of them admitted now."""
import json
import random

random.seed(60)
OUT = str(__import__('pathlib').Path(__file__).with_name('demo_60_patients.sql'))

DOC = '9e0f0580-7a2f-4684-8aa2-f34ea9ab6c64'   # LAN test doctor
NURSE = '745004b9-12cd-4c0b-a5ce-0714bc7b5af6'  # LAN test nurse

def pid(i): return f'5eed6000-0000-4000-8000-{i:012d}'
def eid(i, j): return f'5eed6100-0000-4000-8000-{i * 10 + j:012d}'
def gid(prefix, i, j=0): return f'5eed{prefix}-0000-4000-8000-{i * 10 + j:012d}'

def q(s):
    return 'null' if s is None else "'" + str(s).replace("'", "''") + "'"

def ago(days=0, hours=0):
    return f"(now() - interval '{days} days {hours} hours')"

def ahead(days):
    return f"(current_date + {days})"

MALE = ['Yousef', 'Ahmad', 'Omar', 'Khaled', 'Mahmoud', 'Ibrahim', 'Mohammed',
        'Hassan', 'Ali', 'Sami', 'Tariq', 'Nabil', 'Fadi', 'Rami', 'Ziad',
        'Bilal', 'Karim', 'Adel', 'Mustafa', 'Hamza']
FEMALE = ['Fatima', 'Aisha', 'Mariam', 'Huda', 'Layla', 'Noor', 'Rania',
          'Samira', 'Dalia', 'Hanan', 'Amal', 'Reem', 'Salma', 'Yasmin',
          'Lina', 'Asma', 'Zeinab', 'Hiba', 'Rasha', 'Mona']
FAMILY = ['Al-Masri', 'Haddad', 'Nasser', 'Khalil', 'Saleh', 'Abu Zaid',
          'Qassem', 'Darwish', 'Hamdan', 'Shaheen', 'Barakat', 'Odeh',
          'Jaber', 'Mansour', 'Awad', 'Salem', 'Hijazi', 'Najjar', 'Rizq',
          'Zaqout']

P = []
def add(line, sex, age, admitted, dx, icd, chronic=False, **extra):
    P.append(dict(line=line, sex=sex, age=age, admitted=admitted, dx=dx,
                  icd=icd, chronic=chronic, extra=extra))

# --- Admitted (30) -----------------------------------------------------------
add('PAED', 'male', 3, True, 'Severe malaria', 'B50.9')
add('PAED', 'female', 1, True, 'Pneumonia', 'J18.9')
add('PAED', 'male', 2, True, 'Severe acute malnutrition', 'E43')
add('PAED', 'female', 5, True, 'Acute gastroenteritis with dehydration', 'A09')
add('PAED', 'male', 7, True, 'Scald burns, 12% TBSA', 'T31.1')
add('PAED', 'female', 9, True, 'Acute asthma exacerbation', 'J45.9', chronic=True)
add('OBGYN', 'female', 27, True, 'Pre-eclampsia', 'O14.1', preg=34)
add('OBGYN', 'female', 24, True, 'Active labour', 'O80', preg=39, labour=True)
add('OBGYN', 'female', 31, True, 'Threatened miscarriage', 'O20.0', preg=11)
add('OBGYN', 'female', 29, True, 'Ruptured ectopic pregnancy, post-laparotomy', 'O00.1')
add('OBGYN', 'female', 35, True, 'Postpartum haemorrhage', 'O72.1', preg='delivered:1')
add('OBGYN', 'female', 22, True, 'Hyperemesis gravidarum', 'O21.1', preg=9)
add('ORTHO', 'male', 26, True, 'Open tibia fracture, gunshot', 'S82.2',
    fracture=('tibia', 'shaft', 'right', True, 'IIIA', 'gunshot', 'stabilised'),
    fixation=('externalFixator', 6, 24), injuries=[('Right lower leg', 'Gunshot wound, open fracture')])
add('ORTHO', 'male', 34, True, 'Femoral shaft fracture', 'S72.3',
    fracture=('femur', 'shaft', 'left', False, None, 'roadTraffic', 'acute'),
    fixation=('skeletalTraction', 1, 24))
add('ORTHO', 'female', 72, True, 'Neck of femur fracture', 'S72.0',
    fracture=('femur', 'proximal', 'right', False, None, 'fall', 'acute'),
    fixation=('skinTraction', None, None))
add('ORTHO', 'male', 19, True, 'Open forearm fracture, blast', 'S52.6',
    fracture=('radius', 'shaft', 'left', True, 'II', 'blast', 'stabilised'),
    fixation=('externalFixator', 4, 24), injuries=[('Left forearm', 'Blast fragment wound, open fracture')])
add('ORTHO', 'male', 41, True, 'Humeral shaft fracture', 'S42.3',
    fracture=('humerus', 'shaft', 'right', False, None, 'fall', 'healing'),
    fixation=('backslab', None, None))
add('ORTHO', 'male', 30, True, 'Pelvic fracture', 'S32.8',
    fracture=('pelvis', None, 'na', False, None, 'crush', 'acute'))
add('ORTHO', 'female', 45, True, 'Bimalleolar ankle fracture', 'S82.8',
    fracture=('ankle', 'intraArticular', 'left', False, None, 'fall', 'stabilised'),
    fixation=('cast', None, None))
add('GSURG', 'male', 23, True, 'Penetrating abdominal fragment wound, post-laparotomy', 'S36.5',
    injuries=[('Abdomen', 'Fragment wound, laparotomy done')])
add('GSURG', 'female', 17, True, 'Acute appendicitis', 'K35.8')
add('GSURG', 'male', 58, True, 'Incarcerated inguinal hernia', 'K40.3')
add('GSURG', 'male', 32, True, 'Flame burns, 20% TBSA', 'T31.2',
    injuries=[('Chest', 'Partial-thickness flame burn'), ('Right arm', 'Partial-thickness flame burn')])
add('GSURG', 'male', 28, True, 'Fragment wounds of the thigh', 'S71.1',
    injuries=[('Left thigh', 'Fragment wounds, debrided')],
    register=('wound_care', 'Granulating', 2))
add('GSURG', 'female', 61, True, 'Diabetic foot ulcer, debrided', 'E11.5', chronic=True,
    register=('wound_care', 'Acute', 1))
add('GMED', 'female', 19, True, 'Diabetic ketoacidosis', 'E10.1', chronic=True,
    register=('chronic_disease', 'Not controlled', 14))
add('GMED', 'male', 66, True, 'Hypertensive urgency', 'I10', chronic=True,
    register=('chronic_disease', 'Not controlled', 10))
add('GMED', 'male', 70, True, 'COPD exacerbation', 'J44.1', chronic=True,
    register=('chronic_disease', 'Not controlled', 21))
add('GMED', 'female', 74, True, 'Decompensated heart failure', 'I50.0', chronic=True,
    register=('chronic_disease', 'Not controlled', 14))
add('GMED', 'male', 63, True, 'Ischaemic stroke', 'I63.9')

# --- Not admitted (30) -------------------------------------------------------
add('PAED', 'male', 6, False, 'Asthma', 'J45.9', chronic=True, today_visit=True)
add('PAED', 'female', 2, False, 'Moderate acute malnutrition', 'E44')
add('PAED', 'male', 4, False, 'Acute otitis media', 'H66.9')
add('PAED', 'female', 10, False, 'Epilepsy', 'G40.9', chronic=True,
    register=('chronic_disease', 'Controlled', 45))
add('PAED', 'male', 8, False, 'Iron-deficiency anaemia', 'D50.9')
add('PAED', 'female', 0, False, 'Upper respiratory tract infection', 'J06.9', today_visit=True)
add('OBGYN', 'female', 26, False, 'Antenatal care, 20 weeks', 'Z34.9', preg=20, today_visit=True)
add('OBGYN', 'female', 33, False, 'Gestational diabetes', 'O24.4', preg=28)
add('OBGYN', 'female', 42, False, 'Uterine fibroids', 'D25.9')
add('OBGYN', 'female', 25, False, 'Polycystic ovary syndrome', 'E28.2')
add('OBGYN', 'female', 30, False, 'Postnatal check', 'Z39.2', preg='delivered:21')
add('OBGYN', 'female', 38, False, 'Heavy menstrual bleeding', 'N92.0')
add('ORTHO', 'male', 24, False, 'Healing tibia fracture, follow-up', 'S82.2',
    fracture=('tibia', 'shaft', 'left', False, None, 'fall', 'healing'),
    fixation=('cast', None, None), past_admission=True)
add('ORTHO', 'male', 16, False, 'Clavicle fracture', 'S42.0',
    fracture=('clavicle', 'shaft', 'right', False, None, 'fall', 'healing'))
add('ORTHO', 'female', 55, False, 'Malunited distal radius fracture', 'S52.5',
    fracture=('radius', 'distal', 'left', False, None, 'fall', 'malunion'))
add('ORTHO', 'female', 64, False, 'Knee osteoarthritis', 'M17.9', chronic=True, today_visit=True)
add('ORTHO', 'male', 39, False, 'Mechanical low back pain', 'M54.5')
add('ORTHO', 'male', 29, False, 'Delayed union of femoral fracture', 'S72.3',
    fracture=('femur', 'shaft', 'right', False, None, 'gunshot', 'delayedUnion'),
    fixation=('externalFixator', 6, 24), past_admission=True)
add('GSURG', 'female', 21, False, 'Post-appendicectomy wound check', 'Z48.0', past_admission=True)
add('GSURG', 'male', 67, False, 'Venous leg ulcer', 'I83.0', chronic=True,
    register=('wound_care', 'Granulating', -3))
add('GSURG', 'male', 44, False, 'Lipoma of the back', 'D17.1')
add('GSURG', 'female', 36, False, 'Haemorrhoids', 'K64.9')
add('GSURG', 'male', 25, False, 'Healing fragment wound of the calf', 'S81.8',
    register=('wound_care', 'Epithelialising', -6), today_visit=True)
add('GSURG', 'male', 52, False, 'Inguinal hernia awaiting repair', 'K40.9')
add('GMED', 'male', 57, False, 'Type 2 diabetes', 'E11.9', chronic=True,
    register=('chronic_disease', 'Controlled', 30), today_visit=True)
add('GMED', 'female', 62, False, 'Hypertension', 'I10', chronic=True,
    register=('chronic_disease', 'Controlled', 60))
add('GMED', 'female', 34, False, 'Asthma', 'J45.9', chronic=True,
    register=('chronic_disease', 'Controlled', -10))
add('GMED', 'male', 28, False, 'Epilepsy', 'G40.9', chronic=True,
    register=('chronic_disease', 'Not controlled', -4))
add('GMED', 'male', 69, False, 'Chronic heart failure', 'I50.9', chronic=True,
    register=('chronic_disease', 'Not controlled', -1))
add('GMED', 'female', 48, False, 'Hypothyroidism', 'E03.9', chronic=True)

assert len(P) == 60 and sum(p['admitted'] for p in P) == 30

WARD = {'PAED': 'PEDW', 'OBGYN': 'MATW', 'ORTHO': 'ORTW', 'GSURG': 'SURW', 'GMED': 'MEDW'}
CLINIC = {'PAED': 'PEDC', 'OBGYN': 'ANCC', 'ORTHO': 'ORTC', 'GSURG': 'SURC', 'GMED': 'MEDC'}

pools = {'male': list(MALE), 'female': list(FEMALE)}
for v in pools.values():
    random.shuffle(v)

def first_name(sex):
    pool = pools[sex]
    if not pool:
        pool.extend(MALE if sex == 'male' else FEMALE)
        random.shuffle(pool)
    return pool.pop()

def vitals_for(age, sick):
    if age < 1: hr, rr, sbp = random.randint(115, 150), random.randint(32, 45), None
    elif age < 6: hr, rr, sbp = random.randint(95, 130), random.randint(24, 34), random.randint(85, 100)
    elif age < 13: hr, rr, sbp = random.randint(80, 115), random.randint(18, 26), random.randint(95, 112)
    else: hr, rr, sbp = random.randint(64, 98), random.randint(14, 20), random.randint(108, 138)
    if sick: hr += random.randint(5, 12)
    bp = None if sbp is None else f'{sbp}/{sbp - random.randint(35, 50)}'
    temp = round(random.uniform(36.5, 38.0 if sick else 37.4), 1)
    return hr, rr, bp, temp, random.randint(95, 99)

S = []
def stmt(s): S.append(s)

beds = {w: 0 for w in WARD.values()}
names = set()
for n, p in enumerate(P, start=1):
    sex, age, line, x = p['sex'], p['age'], p['line'], p['extra']
    while True:
        name = f'{first_name(sex)} {random.choice(FAMILY)}'
        if name not in names:
            names.add(name); break
    dob = f"(current_date - interval '{age} years' - interval '{random.randint(10, 300)} days')::date"
    stmt(f"""insert into public.patients (id, name, date_of_birth, national_id, gender, phone_numbers, blood_group, allergy_status, created_by, created_at)
values ({q(pid(n))}, {q(name)}, {dob}, {q(f'DEMO-P-{n:03d}')}, {q(sex)}, array['059{random.randint(1000000, 9999999)}'], {q(random.choice(['A+', 'O+', 'B+', 'O-', 'AB+', 'A-']))}, {q('nkda' if random.random() < 0.8 else 'unknown')}, {q(DOC)}, {ago(90)});""")

    # Pregnancy first, so a chart opened for her takes Maternity.
    preg_id = None
    preg = x.get('preg')
    if preg is not None:
        preg_id = gid('6200', n)
        if isinstance(preg, int):
            stmt(f"""insert into public.pregnancies (id, patient_id, status, lmp, gravida, para, created_by, created_at)
values ({q(preg_id)}, {q(pid(n))}, 'active', (current_date - {preg * 7}), {random.randint(1, 5)}, {random.randint(0, 3)}, {q(DOC)}, {ago(max(preg * 7 - 42, 2))});""")
        else:
            days = int(preg.split(':')[1])
            stmt(f"""insert into public.pregnancies (id, patient_id, status, lmp, gravida, para, created_by, created_at)
values ({q(preg_id)}, {q(pid(n))}, 'active', (current_date - {days + 280}), {random.randint(2, 5)}, {random.randint(1, 3)}, {q(DOC)}, {ago(days + 120)});""")
            stmt(f"""update public.pregnancies set status = 'delivered', ended_at = {ago(days)} where id = {q(preg_id)};""")

    encs = []
    line_sql = f"(select id from public.service_lines where code = {q(line)})"
    clinic_sql = f"(select id from public.outpatient_clinics where code = {q(CLINIC[line])})"
    clinic_name = f"(select name from public.outpatient_clinics where code = {q(CLINIC[line])})"
    ward_id = f"(select id from public.wards where code = {q(WARD[line])})"
    ward_name = f"(select name from public.wards where code = {q(WARD[line])})"
    inj = 'null'
    if x.get('injuries'):
        inj = q(json.dumps([{'bodyRegion': r, 'finding': f, 'isPosterior': False}
                            for r, f in x['injuries']])) + '::jsonb'

    def opd(j, days, open_today=False, disp='scheduleOpd'):
        e = eid(n, j)
        if open_today:
            t, end, dsp, by, ready = ago(0, random.randint(1, 3)), 'null', 'null', 'null', 'now()'
        else:
            t = ago(days, random.randint(0, 5))
            end, dsp, by, ready = f"({t} + interval '35 minutes')", q(disp), q(DOC), 'null'
        stmt(f"""insert into public.encounters (id, patient_id, type, "timestamp", created_by, clinic_id, clinic_name, service_line_id, discharge_date_time, disposition, discharged_by_id, ready_at)
values ({q(e)}, {q(pid(n))}, 'opd', {t}, {q(DOC)}, {clinic_sql}, {clinic_name}, {line_sql}, {end}, {dsp}, {by}, {ready});""")
        encs.append((e, 'opd', open_today))
        return e

    if p['admitted']:
        stay = random.randint(1, 12)
        if random.random() < 0.5:
            opd(1, stay + random.randint(15, 60))
        er = eid(n, 2)
        triage = 'immediate' if x.get('injuries') and random.random() < 0.5 else random.choice(['urgent', 'urgent', 'nonUrgent'])
        stmt(f"""insert into public.encounters (id, patient_id, type, "timestamp", created_by, triage_level, er_room_id, arrival_mode, anatomical_injuries, discharge_date_time, disposition, discharged_by_id)
values ({q(er)}, {q(pid(n))}, 'er', {ago(stay, 3)}, {q(DOC)}, {q(triage)}, (select id from public.er_rooms where name = {q('Red' if triage == 'immediate' else 'Yellow')}), {q(random.choice(['Ambulance', 'Private vehicle', 'Walk-in']))}, {inj}, {ago(stay, 1)}, 'inpatientAdmission', {q(DOC)});""")
        encs.append((er, 'er', False))
        beds[WARD[line]] += 1
        main = eid(n, 3)
        stmt(f"""insert into public.encounters (id, patient_id, type, "timestamp", created_by, admission_date_time, parent_encounter_id, service_line_id, ward_id, ward_number, bed_number, anatomical_injuries)
values ({q(main)}, {q(pid(n))}, 'admission', {ago(stay, 1)}, {q(DOC)}, {ago(stay, 1)}, {q(er)}, {line_sql}, {ward_id}, {ward_name}, {q(str(beds[WARD[line]]))}, {inj});""")
        encs.append((main, 'admission', True))
    else:
        k = random.choice([2, 3])
        if x.get('today_visit'):
            k -= 1  # today's visit makes up the count
        days = sorted(random.sample(range(7, 85), max(k, 1)), reverse=True)
        rest = days
        if x.get('past_admission') and k >= 2:
            a, d0 = eid(n, 1), days[0]
            stmt(f"""insert into public.encounters (id, patient_id, type, "timestamp", created_by, admission_date_time, service_line_id, ward_id, ward_number, discharge_date_time, disposition, discharged_by_id)
values ({q(a)}, {q(pid(n))}, 'admission', {ago(d0)}, {q(DOC)}, {ago(d0)}, {line_sql}, {ward_id}, {ward_name}, {ago(d0 - 4)}, 'scheduleOpd', {q(DOC)});""")
            encs.append((a, 'admission', False))
            rest = days[1:]
        elif k >= 2 and random.random() < 0.3:
            er, d0 = eid(n, 1), days[0]
            stmt(f"""insert into public.encounters (id, patient_id, type, "timestamp", created_by, triage_level, er_room_id, discharge_date_time, disposition, discharged_by_id)
values ({q(er)}, {q(pid(n))}, 'er', {ago(d0)}, {q(DOC)}, 'nonUrgent', (select id from public.er_rooms where name = 'Yellow'), ({ago(d0)} + interval '3 hours'), 'scheduleOpd', {q(DOC)});""")
            encs.append((er, 'er', False))
            rest = days[1:]
        main = None
        for j, d in enumerate(rest, start=2):
            last = j == len(rest) + 1 and not x.get('today_visit')
            main = opd(j, d, disp='dischargeHome' if last else 'scheduleOpd')
        if x.get('today_visit'):
            main = opd(9, 0, open_today=True)
        assert 2 <= len(encs) <= 3, (n, len(encs))

    # Diagnoses: this visit's, and the long-term problem.
    dname = p['dx']
    stmt(f"""insert into public.diagnoses (patient_id, encounter_id, scope, diagnosis_name, icd10_code, icd10_title, severity, certainty, stage, status, priority, is_primary, diagnosed_by_id, diagnosed_by_name, diagnosed_by_role)
values ({q(pid(n))}, {q(main)}, 'encounter', {q(dname)}, {q(p['icd'])}, {q(dname)}, {q('severe' if p['admitted'] else 'moderate')}, 'confirmed', 'confirmed', 'active', 'primary', true, {q(DOC)}, 'LAN test doctor', 'doctor');""")
    if p['chronic']:
        stmt(f"""insert into public.diagnoses (patient_id, scope, diagnosis_name, icd10_code, icd10_title, severity, certainty, stage, status, priority, is_primary, onset_date, diagnosed_by_id, diagnosed_by_name, diagnosed_by_role)
values ({q(pid(n))}, 'chronicProblem', {q(dname)}, {q(p['icd'])}, {q(dname)}, 'moderate', 'confirmed', 'chronicCondition', 'active', 'secondary', false, (current_date - {random.randint(200, 3000)}), {q(DOC)}, 'LAN test doctor', 'doctor');""")

    # Vitals: two sets for an inpatient now, one for every other visit.
    for (e, typ, is_open) in encs:
        if typ == 'admission' and is_open:
            whens = [ago(0, 12), ago(0, 2)]
        elif typ == 'opd' and is_open:
            whens = ['now()']
        else:
            whens = [f"((select \"timestamp\" from public.encounters where id = {q(e)}) + interval '15 minutes')"]
        for w in whens:
            hr, rr, bp, temp, spo2 = vitals_for(age, typ == 'admission')
            stmt(f"""insert into public.vitals (patient_id, encounter_id, "timestamp", blood_pressure, heart_rate, temperature, respiratory_rate, spo2, pain_level, created_by, taken_by)
values ({q(pid(n))}, {q(e)}, {w}, {q(bp)}, {hr}, {temp}, {rr}, {spo2}, {random.randint(0, 5)}, {q(NURSE)}, 'LAN test nurse');""")

    if x.get('labour'):
        stmt(f"""insert into public.labour_records (pregnancy_id, encounter_id, patient_id, status, active_phase_at, created_by)
values ({q(preg_id)}, {q(main)}, {q(pid(n))}, 'active', {ago(0, 3)}, {q(DOC)});""")

    fr = x.get('fracture')
    if fr:
        bone, seg, side, is_open, gustilo, mech, status = fr
        fid = gid('6300', n)
        injured = 80 if x.get('past_admission') else (random.randint(2, 12) if p['admitted'] else random.randint(20, 70))
        wb = 'partial' if status in ('healing', 'malunion') else 'nonWeightBearing'
        stmt(f"""insert into public.fractures (id, patient_id, encounter_id, bone, segment, side, is_open, gustilo_grade, mechanism, injured_on, status, weight_bearing, created_by)
values ({q(fid)}, {q(pid(n))}, {q(main)}, {q(bone)}, {q(seg)}, {q(side)}, {str(is_open).lower()}, {q(gustilo)}, {q(mech)}, (current_date - {injured}), {q(status)}, {q(wb)}, {q(DOC)});""")
        fx = x.get('fixation')
        if fx:
            method, pins, every = fx
            xid = gid('6400', n)
            stmt(f"""insert into public.fracture_fixations (id, fracture_id, patient_id, encounter_id, method, applied_at, pin_count, pin_care_every_hours, applied_by, applied_by_name)
values ({q(xid)}, {q(fid)}, {q(pid(n))}, {q(main)}, {q(method)}, {ago(min(injured, 9), 2)}, {pins if pins else 'null'}, {every if every else 'null'}, {q(DOC)}, 'LAN test doctor');""")
            # Pin care done this morning on some fixators and not others, so
            # the ward's list has both.
            if pins and n % 2 == 0:
                stmt(f"""insert into public.fracture_observations (fracture_id, fixation_id, patient_id, encounter_id, kind, observed_at, pin_site_grade, discharge, recorded_by, recorded_by_name)
values ({q(fid)}, {q(xid)}, {q(pid(n))}, {q(main)}, 'pinSite', {ago(0, 3)}, 1, 'serous', {q(NURSE)}, 'LAN test nurse');""")

    reg = x.get('register')
    if reg:
        module, phase, due = reg
        stmt(f"""insert into public.module_episodes (patient_id, module, encounter_id, status, phase, next_due, enrolled_for, created_by, created_by_name, created_at)
values ({q(pid(n))}, {q(module)}, {q(main)}, 'active', {q(phase)}, {ahead(due)}, {q(dname)}, {q(DOC)}, 'LAN test doctor', {ago(random.randint(20, 80))});""")

body = '\n'.join('  ' + s.replace('\n', '\n  ') for s in S)
sql = f"""-- Demo data: 60 patients across the hospital's five service lines.
--
-- NOT a migration. Run by hand against a development database, never the
-- hospital's real one:
--   docker exec -i supabase_db_icrc_fieldhospital psql -U postgres \\
--     -d postgres -v ON_ERROR_STOP=1 < supabase/seeds/demo_60_patients.sql
-- Remove with supabase/seeds/remove_demo_60_patients.sql. Generated by
-- generate_demo_60_patients.py beside it: edit that, not this file.
--
--   60 patients, 12 per line (Paediatrics, Obs & Gyne, Orthopaedics,
--      General Surgery, General Medicine), aged 0 to 74, national_id
--      DEMO-P-001 .. DEMO-P-060
--   30 admitted now, 6 per line on the line's own ward, each through an
--      ER visit, about half after an earlier clinic visit
--   30 outpatients with 2-3 visits: clinic visits, an ER visit or a past
--      admission; 6 are in clinic today
--   a diagnosis on every patient's latest visit, and a chronic problem
--      where the condition is long-term; vitals on every visit
--   8 pregnancies (one in active labour, two delivered), 11 fractures, with
--      their fixation (pin care due on some fixators, done on others),
--      14 Chronic disease and Wound care register entries, some overdue
--
-- Authored as LAN test doctor and LAN test nurse. Times are relative to
-- when it runs. The notify triggers are off while it runs, so no inbox
-- fills with someone else's past. A second run finds DEMO-P-001 and stops.

do $seed$
begin
  if exists (select 1 from public.patients where national_id = 'DEMO-P-001') then
    raise notice 'The demo patients are already here; nothing done.';
    return;
  end if;
  if not exists (select 1 from public.profiles where id = '{DOC}')
     or not exists (select 1 from public.profiles where id = '{NURSE}') then
    raise exception 'LAN test doctor and LAN test nurse are needed to author the demo.';
  end if;

  alter table public.vitals disable trigger vitals_notify_critical;
  alter table public.encounters disable trigger encounters_notify_triage;

{body}

  alter table public.vitals enable trigger vitals_notify_critical;
  alter table public.encounters enable trigger encounters_notify_triage;

  raise notice 'Seeded % demo patients, % of them admitted.',
    (select count(*) from public.patients where national_id like 'DEMO-P-%'),
    (select count(distinct e.patient_id) from public.encounters e
       join public.patients p on p.id = e.patient_id
      where p.national_id like 'DEMO-P-%' and e.type = 'admission'
        and e.discharge_date_time is null);
end
$seed$;
"""
open(OUT, 'w').write(sql)

remove = """-- Removes the demo patients of demo_60_patients.sql (national_id DEMO-P-*)
-- and everything recorded for them. Run by hand, like the seed.

do $remove$
declare
  v_ids uuid[];
  t record;
begin
  select array_agg(id) into v_ids from public.patients
   where national_id like 'DEMO-P-%';
  if v_ids is null then
    raise notice 'No demo patients to remove.';
    return;
  end if;

  delete from public.audit_events
   where (entity_type = 'module_episodes'
          and entity_id in (select id::text from public.module_episodes
                             where patient_id = any (v_ids)))
      or (entity_type = 'encounters'
          and entity_id in (select id::text from public.encounters
                             where patient_id = any (v_ids)));

  -- Children first, then everything else that names the patient.
  delete from public.fracture_observations where patient_id = any (v_ids);
  delete from public.fracture_fixations where patient_id = any (v_ids);
  delete from public.fractures where patient_id = any (v_ids);
  delete from public.labour_records where patient_id = any (v_ids);
  for t in
    select c.table_name from information_schema.columns c
      join information_schema.tables x
        on x.table_schema = c.table_schema and x.table_name = c.table_name
     where c.table_schema = 'public' and c.column_name = 'patient_id'
       and x.table_type = 'BASE TABLE'
       and c.table_name not in ('patients', 'encounters')
  loop
    execute format('delete from public.%I where patient_id = any ($1)', t.table_name)
      using v_ids;
  end loop;

  update public.encounters set parent_encounter_id = null, follow_up_encounter_id = null
   where patient_id = any (v_ids);
  delete from public.encounters where patient_id = any (v_ids);
  delete from public.patients where id = any (v_ids);
  raise notice 'Removed % demo patients.', cardinality(v_ids);
end
$remove$;
"""
open(OUT.replace('demo_60_patients.sql', 'remove_demo_60_patients.sql'), 'w').write(remove)
print('beds', beds)
