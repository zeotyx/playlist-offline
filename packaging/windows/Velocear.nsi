Unicode true
Name "Velocear"
Caption "Install Velocear"
OutFile "${OUTPUT_DIR}\Velocear-Setup.exe"
InstallDir "$LOCALAPPDATA\Programs\Velocear"
InstallDirRegKey HKCU "Software\Velocear" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID zlib
BrandingText "Velocear"

VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey "ProductName" "Velocear"
VIAddVersionKey "ProductVersion" "${APP_VERSION}"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
VIAddVersionKey "FileDescription" "Velocear Windows installer"
VIAddVersionKey "CompanyName" "Velocear"
VIAddVersionKey "LegalCopyright" "Copyright (C) 2026 Axel"

!include "MUI2.nsh"
!define MUI_ABORTWARNING
!define MUI_ICON "${REPO_ROOT}\windows\runner\resources\app_icon.ico"
!define MUI_UNICON "${REPO_ROOT}\windows\runner\resources\app_icon.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\velocear.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Launch Velocear"
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\THIRD_PARTY_NOTICES.md"
!define MUI_FINISHPAGE_SHOWREADME_TEXT "View third-party notices"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Velocear"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

InstType "Standard"

Section "Velocear" MainSection
  SectionIn RO
  SetShellVarContext current
  SetOutPath "$INSTDIR"
  File /r "${BUNDLE_DIR}\*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  WriteRegStr HKCU "Software\Velocear" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "Velocear"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "Velocear"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\velocear.exe"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" "$\"$INSTDIR\Uninstall.exe$\""
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" "$\"$INSTDIR\Uninstall.exe$\" /S"
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1

  CreateDirectory "$SMPROGRAMS\Velocear"
  CreateShortCut "$SMPROGRAMS\Velocear\Velocear.lnk" "$INSTDIR\velocear.exe" "" "$INSTDIR\velocear.exe" 0 SW_SHOWNORMAL "" "Open Velocear"
  CreateShortCut "$SMPROGRAMS\Velocear\Uninstall Velocear.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\Uninstall.exe" 0 SW_SHOWNORMAL "" "Uninstall Velocear"
SectionEnd

Section "Desktop shortcut" DesktopShortcut
  SectionIn 1
  SetShellVarContext current
  CreateShortCut "$DESKTOP\Velocear.lnk" "$INSTDIR\velocear.exe" "" "$INSTDIR\velocear.exe" 0 SW_SHOWNORMAL "" "Open Velocear"
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  Delete "$DESKTOP\Velocear.lnk"
  Delete "$SMPROGRAMS\Velocear\Velocear.lnk"
  Delete "$SMPROGRAMS\Velocear\Uninstall Velocear.lnk"
  RMDir "$SMPROGRAMS\Velocear"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"
  DeleteRegKey HKCU "Software\Velocear"
  SetOutPath "$TEMP"
  !include "${UNINSTALL_MANIFEST}"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
SectionEnd
