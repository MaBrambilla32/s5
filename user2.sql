DECLARE
    /* ano ingresado por variable bind para parametrizar el proceso */
    v_anno NUMBER := :b_anno;

    /* arreglo varray con los tipos de transaccion a procesar */
    TYPE t_varray_tipos IS VARRAY(2) OF VARCHAR2(40);
    v_tipos t_varray_tipos := t_varray_tipos(
        'Avance en Efectivo',
        'Súper Avance en Efectivo'
    );

    /* variables para calculo del aporte y porcentaje sbif */
    v_aporte     NUMBER(10);
    v_porcentaje NUMBER(2);

    /* excepcion definida por el usuario cuando no existe tramo */
    e_sin_tramo EXCEPTION;

    /* cursor explicito que obtiene el detalle de transacciones */
    CURSOR c_trans IS
        SELECT
            c.numrun,
            c.dvrun,
            tc.nro_tarjeta,
            t.nro_transaccion,
            t.fecha_transaccion,
            tp.nombre_tptran_tarjeta AS tipo_transaccion,
            ROUND(t.monto_total_transaccion) AS monto
        FROM cliente c
        JOIN tarjeta_cliente tc
            ON c.numrun = tc.numrun
        JOIN transaccion_tarjeta_cliente t
            ON tc.nro_tarjeta = t.nro_tarjeta
        JOIN tipo_transaccion_tarjeta tp
            ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno
          AND tp.nombre_tptran_tarjeta IN (
              'Avance en Efectivo',
              'Súper Avance en Efectivo'
          )
        ORDER BY t.fecha_transaccion, c.numrun;

    /* cursor con parametro para generar resumen mensual por tipo */
    CURSOR c_resumen (p_tipo VARCHAR2) IS
        SELECT
            TO_CHAR(t.fecha_transaccion,'MMYYYY') mes_anno,
            SUM(ROUND(t.monto_total_transaccion)) total
        FROM transaccion_tarjeta_cliente t
        JOIN tipo_transaccion_tarjeta tp
            ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_anno
          AND tp.nombre_tptran_tarjeta = p_tipo
        GROUP BY TO_CHAR(t.fecha_transaccion,'MMYYYY')
        ORDER BY mes_anno;

BEGIN
    /* limpieza de tablas antes de cargar informacion */
    EXECUTE IMMEDIATE 'TRUNCATE TABLE detalle_aporte_sbif';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE resumen_aporte_sbif';

    /* masivo del detalle de transacciones */
    FOR r IN c_trans LOOP
        BEGIN
            /* obtencion del porcentaje segun tramo del monto */
            SELECT porc_aporte_sbif
            INTO v_porcentaje
            FROM tramo_aporte_sbif
            WHERE r.monto BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;
        EXCEPTION
            /* manejo cuando no existe tramo */
            WHEN NO_DATA_FOUND THEN
                RAISE e_sin_tramo;
        END;

        /* calculo del aporte sbif */
        v_aporte := ROUND(r.monto * v_porcentaje / 100);

        /*  detalle del aporte */
        INSERT INTO detalle_aporte_sbif (
            numrun,
            dvrun,
            nro_tarjeta,
            nro_transaccion,
            fecha_transaccion,
            tipo_transaccion,
            monto_transaccion,
            aporte_sbif
        ) VALUES (
            r.numrun,
            r.dvrun,
            r.nro_tarjeta,
            r.nro_transaccion,
            r.fecha_transaccion,
            r.tipo_transaccion,
            r.monto,
            v_aporte
        );
    END LOOP;

    /* resumen mensual por tipo de transaccion */
    FOR i IN 1 .. v_tipos.COUNT LOOP
        FOR r2 IN c_resumen(v_tipos(i)) LOOP
            INSERT INTO resumen_aporte_sbif (
                mes_anno,
                tipo_transaccion,
                monto_total_transacciones,
                aporte_total_abif
            ) VALUES (
                r2.mes_anno,
                v_tipos(i),
                r2.total,
                ROUND(r2.total * 0.01)
            );
        END LOOP;
    END LOOP;

    /* confirmacion de la transaccion */
    COMMIT;

EXCEPTION
    /* manejo de excepciones predefinidas y de usuario */
    WHEN ZERO_DIVIDE THEN
        ROLLBACK;
    WHEN e_sin_tramo THEN
        ROLLBACK;
    WHEN OTHERS THEN
        ROLLBACK;
END;
/
