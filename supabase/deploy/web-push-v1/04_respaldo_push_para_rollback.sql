-- SOLO LECTURA. Usar antes de rollback si las tablas ya existen.
-- Contiene endpoints y claves de suscripción: exportar completo fuera de Git y del chat.
-- En instalación parcial ejecutar solamente los SELECT de tablas existentes.
SELECT name, pg_catalog.to_regclass(name) IS NOT NULL AS installed
FROM (VALUES ('private.push_subscriptions'), ('private.push_test_limits'),
  ('private.push_events'), ('private.push_deliveries')) AS t(name);

SELECT * FROM private.push_subscriptions ORDER BY endpoint;
SELECT count(*) FROM private.push_subscriptions;
SELECT * FROM private.push_test_limits ORDER BY user_id;
SELECT count(*) FROM private.push_test_limits;
SELECT * FROM private.push_events ORDER BY created_at, id;
SELECT count(*) FROM private.push_events;
SELECT * FROM private.push_deliveries ORDER BY created_at, id;
SELECT count(*) FROM private.push_deliveries;

-- Contrastar cada recuento con las filas realmente exportadas.
