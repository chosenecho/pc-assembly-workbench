@echo off
setlocal
"%~dp0Godot_v4.7.2-stable_win64.exe" --path "%~dp0." res://assets/assembly_library/gallery/gallery.tscn
exit /b %errorlevel%
