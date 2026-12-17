-- Los segmentos se cargan solo durante la preparación del catálogo; el rol de
-- aplicación puede consultarlos pero no modificarlos.
GRANT SELECT ON geo.road_segments TO lexair_api;
