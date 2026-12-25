@echo off
rem xsim unit tests: 65x65 multiplier, bidirectional butterfly (3 modes), ffSampling n=16.
rem Usage : run_unit_tests.bat BASE_RTL     (BASE_RTL = the RTL/ folder of the main repository)
set XILINX_LOCAL_USER_DATA=no
call C:\AMDDesignTools\2025.2\Vivado\settings64.bat
set HERE=%~dp0..
rmdir /s /q work_unit 2>nul
mkdir work_unit
copy /y "%~1\*.v" work_unit >nul
copy /y "%HERE%\rtl\*.v" work_unit >nul
cd work_unit
echo === multiplier
copy /y "%HERE%\tb\tb_mul65.v" . >nul
call xvlog fxp_butterfly_k.v tb_mul65.v | findstr ERROR
call xelab tb_mul65 -s mul --timescale 1ns/1ps >nul
call xsim mul -R | findstr /B /C:"OK" /C:"FAIL" /C:"ERROR"
echo === butterfly
copy /y "%HERE%\tests\butterfly\*" . >nul
call xvlog tb_bf.v fxp_butterfly_ki.v fxp_butterfly_k.v | findstr ERROR
call xelab tb_bf -s bf --timescale 1ns/1ps >nul
call xsim bf -R | findstr /B /C:"MODE" /C:"PASS" /C:"FAIL" /C:"ERROR"
echo === ffSampling n=16 (data in the LSH=62 format)
copy /y "%HERE%\tests\ffs\*" . >nul
for %%f in (ffsampling ffs_cursor samplerz samplerz_ct tb_ffsampling) do call xvlog %%f.v | findstr ERROR
call xelab tb_ffsampling -s ffs --timescale 1ns/1ps -generic_top "LOGN=4" -generic_top "LSH=62" >nul
call xsim ffs -R -testplusarg "PRE=d16_a" | findstr /B /C:"RESULT" /C:"PASS" /C:"FAIL" /C:"MISMATCH"
