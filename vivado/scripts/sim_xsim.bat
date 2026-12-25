@echo off
rem xsim simulation (Vivado 2025.2) of one complete signature.
rem Usage : sim_xsim.bat BASE_RTL VEC_DIR LOGN NCOMP BETA2 MLEN
rem   n = 16  : sim_xsim.bat C:\Ccpvf\RTL ..\vectors\v16 4 32 949221 41
rem   n = 512 : sim_xsim.bat C:\Ccpvf\RTL C:\vec512 9 625 34034726 100   (vectors prepared by prepare_vectors.py)
rem The files of vivado\rtl replace those of BASE_RTL (the "Vivado" variant). To test the unmodified RTL, empty vivado\rtl in the working copy.
set XILINX_LOCAL_USER_DATA=no
call C:\AMDDesignTools\2025.2\Vivado\settings64.bat
set HERE=%~dp0..
rmdir /s /q work_sim 2>nul
mkdir work_sim
copy /y "%~1\*.v" work_sim >nul
copy /y "%HERE%\rtl\*.v" work_sim >nul
copy /y "%HERE%\tb\tb_sign.v" work_sim >nul
copy /y "%~2\*.hex" work_sim >nul
cd work_sim
for %%f in (*.v) do call xvlog %%f | findstr /C:"ERROR"
call xelab tb_sign -s sign --timescale 1ns/1ps -generic_top "LOGN=%3" -generic_top "NCOMP=%4" -generic_top "BETA2=%5" || exit /b 1
call xsim sign -R -testplusarg "DIR=." -testplusarg "MLEN=%6" | findstr /B /C:"DONE" /C:"RESULT" /C:"PASS" /C:"FAIL" /C:"WARNING"
