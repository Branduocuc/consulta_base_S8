-- CASO 1: SEGURIDAD

-- ADMIN O SYS/SYSTEM: crear usuarios.
-- Clave de ejemplo para crear los usuarios.
CREATE USER PRY2205_USER1 IDENTIFIED BY claveejemplos8
DEFAULT TABLESPACE USERS QUOTA 50M ON USERS;

CREATE USER PRY2205_USER2 IDENTIFIED BY claveejemplos8
DEFAULT TABLESPACE USERS QUOTA 20M ON USERS;

GRANT CREATE SESSION TO PRY2205_USER1;
GRANT CREATE SESSION TO PRY2205_USER2;
GRANT CREATE ROLE, CREATE SEQUENCE, CREATE PROCEDURE TO PRY2205_USER2;

-- PRY2205_USER2: crear los roles.
CREATE ROLE PRY2205_ROL_D;
CREATE ROLE PRY2205_ROL_P;

GRANT PRY2205_ROL_D TO PRY2205_USER1;
GRANT PRY2205_ROL_P TO PRY2205_USER2;

-- ADMIN O SYS/SYSTEM: permisos para el rol de desarrollo.
GRANT CREATE TABLE, CREATE VIEW, CREATE SYNONYM, CREATE PUBLIC SYNONYM
TO PRY2205_ROL_D;

-- PRY2205_USER1: ejecutar el archivo CreaEsquemaPoblado de la semana 8.

-- PRY2205_USER1: crear sinonimos publicos para las consultas del USER2.
CREATE OR REPLACE PUBLIC SYNONYM S8_PRESTAMO FOR PRY2205_USER1.PRESTAMO;
CREATE OR REPLACE PUBLIC SYNONYM S8_ALUMNO FOR PRY2205_USER1.ALUMNO;
CREATE OR REPLACE PUBLIC SYNONYM S8_LIBRO FOR PRY2205_USER1.LIBRO;
CREATE OR REPLACE PUBLIC SYNONYM S8_CARRERA FOR PRY2205_USER1.CARRERA;
CREATE OR REPLACE PUBLIC SYNONYM S8_VALOR_MULTA FOR PRY2205_USER1.VALOR_MULTA_PRESTAMO;
CREATE OR REPLACE PUBLIC SYNONYM S8_REBAJA_MULTA FOR PRY2205_USER1.REBAJA_MULTA;
CREATE OR REPLACE PUBLIC SYNONYM S8_DETALLE FOR PRY2205_USER1.DETALLE_PRESTAMO_MENSUAL;

-- PRY2205_USER1: crear sinonimos privados para el caso 3.
CREATE OR REPLACE SYNONYM SIN_DETALLE FOR DETALLE_PRESTAMO_MENSUAL;
CREATE OR REPLACE SYNONYM SIN_PRESTAMO FOR PRESTAMO;
CREATE OR REPLACE SYNONYM SIN_ALUMNO FOR ALUMNO;
CREATE OR REPLACE SYNONYM SIN_CARRERA FOR CARRERA;

-- PRY2205_USER1: dar al rol de consulta solo los permisos necesarios.
GRANT SELECT ON PRESTAMO TO PRY2205_ROL_P;
GRANT SELECT ON ALUMNO TO PRY2205_ROL_P;
GRANT SELECT ON LIBRO TO PRY2205_ROL_P;
GRANT SELECT ON CARRERA TO PRY2205_ROL_P;
GRANT SELECT ON VALOR_MULTA_PRESTAMO TO PRY2205_ROL_P;
GRANT SELECT ON REBAJA_MULTA TO PRY2205_ROL_P;
GRANT SELECT, INSERT ON DETALLE_PRESTAMO_MENSUAL TO PRY2205_ROL_P;


-- CASO 2: INFORME DE PRESTAMOS Y MULTAS

-- PRY2205_USER2: secuencia para el correlativo del informe.
CREATE SEQUENCE SEQ_DET_PRESTAMO_MENSUAL
START WITH 1
INCREMENT BY 1
NOCACHE
NOCYCLE;

-- PRY2205_USER2: guardar los prestamos del mismo mes del ano anterior.
INSERT INTO S8_DETALLE
    (correlativo, fecha_proceso, prestamoid, libro, ejemplarid,
     alumno, carrera, dias_atraso_devolucion, valor_multa)
SELECT
    SEQ_DET_PRESTAMO_MENSUAL.NEXTVAL,
    TO_CHAR(SYSDATE, 'MM/YYYY'),
    datos.prestamoid,
    datos.libro,
    datos.ejemplarid,
    datos.alumno,
    datos.carrera,
    datos.dias_atraso,
    ROUND(
        NVL((SELECT MIN(vm.valor_multa)
             FROM S8_VALOR_MULTA vm
             WHERE datos.dias_atraso BETWEEN vm.cant_dias_ini AND vm.cant_dias_ter), 0)
        * (1 - NVL((SELECT MAX(rm.porc_rebaja_multa)
                    FROM S8_REBAJA_MULTA rm
                    WHERE rm.carreraid = datos.carreraid), 0) / 100)
    )
FROM (
    SELECT
        p.prestamoid,
        l.nombre_libro AS libro,
        p.ejemplarid,
        INITCAP(a.nombre || ' ' || a.apaterno || ' ' || a.amaterno) AS alumno,
        c.descripcion AS carrera,
        c.carreraid,
        CASE
            WHEN TRUNC(NVL(p.fecha_entrega, p.fecha_termino)) > TRUNC(p.fecha_termino)
            THEN TRUNC(p.fecha_entrega) - TRUNC(p.fecha_termino)
            ELSE 0
        END AS dias_atraso
    FROM S8_PRESTAMO p
    JOIN S8_LIBRO l ON p.libroid = l.libroid
    JOIN S8_ALUMNO a ON p.alumnoid = a.alumnoid
    JOIN S8_CARRERA c ON a.carreraid = c.carreraid
    WHERE p.fecha_inicio >= ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -12)
      AND p.fecha_inicio < ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -11)
    ORDER BY p.prestamoid
) datos;

COMMIT;

-- PRY2205_USER2: consultar el informe ordenado.
SELECT correlativo AS correlativo,
       fecha_proceso AS fecha_proceso,
       prestamoid AS prestamoid,
       libro AS libro,
       ejemplarid AS ejemplarid,
       alumno AS alumno,
       carrera AS carrera,
       dias_atraso_devolucion AS dias_atraso_devolucion,
       valor_multa AS valor_multa
FROM S8_DETALLE
WHERE fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
ORDER BY correlativo;


-- CASO 3: VISTA E INDICES

-- PRY2205_USER1: vista del resumen mensual por carrera.
CREATE OR REPLACE VIEW VW_RESUMEN_PRESTAMO_MENSUAL AS
SELECT
    ROWNUM AS correlativo,
    resumen.fecha_proceso,
    resumen.carrera,
    resumen.total_alumnos_carrera,
    resumen.total_alumnos_solic_libro,
    resumen.total_devol_en_plazo,
    resumen.total_devol_fuera_plazo,
    resumen.valor_total_multa
FROM (
    SELECT
        d.fecha_proceso AS fecha_proceso,
        c.descripcion AS carrera,
        (SELECT COUNT(*)
         FROM SIN_ALUMNO alumnos
         WHERE alumnos.carreraid = c.carreraid) AS total_alumnos_carrera,
        COUNT(DISTINCT a.alumnoid) AS total_alumnos_solic_libro,
        SUM(CASE WHEN d.dias_atraso_devolucion = 0 THEN 1 ELSE 0 END)
            AS total_devol_en_plazo,
        SUM(CASE WHEN d.dias_atraso_devolucion > 0 THEN 1 ELSE 0 END)
            AS total_devol_fuera_plazo,
        NVL(SUM(d.valor_multa), 0) AS valor_total_multa
    FROM SIN_DETALLE d
    JOIN SIN_PRESTAMO p ON d.prestamoid = p.prestamoid
    JOIN SIN_ALUMNO a ON p.alumnoid = a.alumnoid
    JOIN SIN_CARRERA c ON a.carreraid = c.carreraid
    WHERE d.fecha_proceso = TO_CHAR(SYSDATE, 'MM/YYYY')
    GROUP BY d.fecha_proceso, c.carreraid, c.descripcion
    ORDER BY c.descripcion ASC
) resumen
WITH READ ONLY;

-- PRY2205_USER1: ver el resumen por carrera.
SELECT *
FROM VW_RESUMEN_PRESTAMO_MENSUAL
ORDER BY carrera ASC;

-- PRY2205_USER1: plan de ejecucion antes del indice.
EXPLAIN PLAN FOR
SELECT *
FROM VW_RESUMEN_PRESTAMO_MENSUAL
ORDER BY carrera ASC;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- PRY2205_USER1: indices para el periodo y los prestamos.
CREATE INDEX IDX_S8_DET_PERIODO
ON DETALLE_PRESTAMO_MENSUAL(fecha_proceso, carrera);

CREATE INDEX IDX_S8_DET_PRESTAMO
ON DETALLE_PRESTAMO_MENSUAL(prestamoid);

-- PRY2205_USER1: plan de ejecucion despues de los indices.
EXPLAIN PLAN FOR
SELECT *
FROM VW_RESUMEN_PRESTAMO_MENSUAL
ORDER BY carrera ASC;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
