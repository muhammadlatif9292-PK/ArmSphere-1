-- Idempotently fix the historical ARMWRESLING typo in persisted organization names
UPDATE organizations
SET name = REPLACE(
  REPLACE(
    REPLACE(name, 'ARMWRESLING', 'ARMWRESTLING'),
    'Armwresling',
    'Armwrestling'
  ),
  'armwresling',
  'armwrestling'
)
WHERE name ILIKE '%ARMWRESLING%';
