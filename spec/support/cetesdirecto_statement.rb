# A synthetic month of cetesdirecto's statement: invented person, account and amounts.
module CetesdirectoStatementText
  def cetesdirecto_text(lots: nil, movements: nil, total: "3,010.00", from: "01/11/2026", to: "30/11/2026")
    lots ||= [ "BONDDIA   PF2     500   $2.00000000   $1,000.00   33.23%   $1.95000000            6.10%",
               "CETES     261203  100   $9.98000000   $998.00     33.16%   $9.93000000   3        6.90%",
               "CETES     270107  50    $9.94000000   $497.00     16.51%   $9.93000000   38       6.95%",
               "UDIBONO   290830  1     $515.00000000 $515.00     17.11%   $500.00000000 1003     3.70%" ]
    movements ||= [ "03/11/26  03/11/26  SVD100000001  INGEFVO       PESOS    PESOS   0    0             0.00   0.00     500.00   500.00",
                    "03/11/26  05/11/26  SVD100000002  COMPRA        CETES    270107  50   9.92000000 63 6.95   496.00   0.00     4.00",
                    "05/11/26  05/11/26  SVD100000003  AMORTIZACION  CETES    261105  100  0             0.00            0.00     1,000.00 1,004.00",
                    "05/11/26  05/11/26  SVD100000003  ISR           CETES    261105  0                  0.50            0.00     1,003.50",
                    "05/11/26  05/11/26  SVD100000004  COMPRA        CETES    261203  100  9.93000000 28 6.90   993.50   0.00     10.00",
                    "20/11/26  20/11/26  SVD100000005  EGREFVO       PESOS    PESOS   0    0             0.00   10.00    0.00     0.00" ]
    <<~TEXT
      cetesdirecto
      Nombre: Ana Ejemplo                     RFC: XXXX000000XX0     CLABE: 000000000000000000
      Domicilio: Calle Inventada 1
      Período del:   #{from} al #{to}
      ISR Retenido del período:   $  0.50        Ingresos del período:   $  500.00
      Intereses del período:      $  20.00       Total de efectivo:      $  0.00
      Total final:   $  #{total}
      Posición final del período
      Emisora   Serie   Títulos   Precio unitario de   Valuación   % de participación   Precio ponderado   Plazo   Tasa ponderada
      #{lots.join("\n")}
      Posición Total    $#{total}
      Posición inicial del período
      Total de cartera:  $  2,500.00
      Total inicial:   $   2,500.00
      Posición Total    $2,500.00
      Movimientos del período
      Saldo inicial    0.00
      #{movements.join("\n")}
      Saldo final    0.00
    TEXT
  end
end
