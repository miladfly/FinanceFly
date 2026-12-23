' Starts the FinanceFly server in the background (no window).
Option Explicit
Dim fso, sh, appDir, dataDir
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
appDir = fso.GetParentFolderName(fso.GetParentFolderName(WScript.ScriptFullName))
dataDir = appDir & "\data"
If Not fso.FolderExists(dataDir) Then fso.CreateFolder dataDir

If Not IsRunning() Then
  sh.CurrentDirectory = appDir
  sh.Run "cmd /c node --disable-warning=ExperimentalWarning server\index.js >> """ & dataDir & "\server.log"" 2>&1", 0, False
End If

Function IsRunning()
  Dim http
  IsRunning = False
  On Error Resume Next
  Set http = CreateObject("MSXML2.ServerXMLHTTP.6.0")
  http.setTimeouts 1000, 1000, 1000, 1000
  http.Open "GET", "http://127.0.0.1:3000/api/auth/status", False
  http.Send
  If Err.Number = 0 Then
    If http.Status = 200 Then IsRunning = True
  End If
  On Error GoTo 0
End Function
