// The orders written most often on a surgical ward, one tap each in the
// plan form. Monitoring and nursing orders carry their usual frequency,
// which the ward is reminded of (parseStandingFrequency); the prescriber
// can change either before adding the order.

/// A common order: what it says, and how often it is carried out.
class OrderPreset {
  final String text;
  final String? frequency;

  const OrderPreset(this.text, [this.frequency]);
}

class OrderPresets {
  OrderPresets._();

  static const monitoring = [
    OrderPreset('Vital signs', 'q4h'),
    OrderPreset('Neuro obs (GCS, pupils, limb power)', 'q1h'),
    OrderPreset('Neurovascular checks', 'q1h'),
    OrderPreset('Capillary blood glucose', 'QDS'),
    OrderPreset('Strict input and output', 'q4h'),
    OrderPreset('Hourly urine output', 'q1h'),
    OrderPreset('Pain score', 'q4h'),
    OrderPreset('Sedation score (RASS)', 'q4h'),
    OrderPreset('Daily weight', 'daily'),
    OrderPreset('Drain output', 'q4h'),
    OrderPreset('SpO2', 'continuous'),
  ];

  /// Nursing care that is not a care order's kind: carried out, not kept to.
  static const nursingCare = [
    OrderPreset('Turn two-hourly', 'q2h'),
    OrderPreset('Head of bed at 30 degrees'),
    OrderPreset('Elevate the limb'),
    OrderPreset('Pressure area care', 'q4h'),
    OrderPreset('Change the dressing', 'daily'),
    OrderPreset('Inspect the wound', 'daily'),
    OrderPreset('Pin-site care', 'BD'),
    OrderPreset('Chest drain care: swing, bubbling, output', 'q4h'),
    OrderPreset('Urinary catheter care', 'BD'),
    OrderPreset('Stoma care', 'daily'),
    OrderPreset('Tracheostomy care', 'q4h'),
    OrderPreset('Oral care', 'q4h'),
    OrderPreset('Incentive spirometry', 'q1h'),
    OrderPreset('Check the cast or splint: circulation, sensation, movement', 'q4h'),
  ];

  /// Done once, at the bedside.
  static const bedside = [
    OrderPreset('Insert IV cannula'),
    OrderPreset('Insert urinary catheter'),
    OrderPreset('Insert NG tube'),
    OrderPreset('12-lead ECG'),
    OrderPreset('Bladder scan'),
    OrderPreset('Nebulisation'),
    OrderPreset('Issue walking aid'),
    OrderPreset('Issue wheelchair'),
  ];

  static const procedures = [
    OrderPreset('Chest tube insertion'),
    OrderPreset('Thoracentesis'),
    OrderPreset('Paracentesis'),
    OrderPreset('Lumbar puncture'),
    OrderPreset('Central line insertion'),
    OrderPreset('Arterial line insertion'),
    OrderPreset('Incision and drainage'),
    OrderPreset('Suturing'),
    OrderPreset('Bedside debridement'),
    OrderPreset('Fasciotomy'),
    OrderPreset('Splint or POP application'),
    OrderPreset('Skin traction'),
    OrderPreset('Skeletal traction'),
    OrderPreset('Joint aspiration'),
    OrderPreset('Oesophagogastroduodenoscopy (OGD)'),
  ];
}
