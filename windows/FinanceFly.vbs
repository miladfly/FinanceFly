' Desktop launcher: makes sure the server runs, then opens FinanceFly in its own window.
Option Explicit
Dim fso, sh, here, i, url
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
url = "http://localhost:3000/"

sh.Run "wscript.exe """ & here & "\start-server.vbs""", 0, True

' wait up to ~20 seconds for the server
For i = 1 To 40
  If Ready() Then Exit For
  WScript.Sleep 500
Next

' open as an app window (Edge, then Chrome), otherwise the default browser
On Error Resume Next
sh.Run "msedge --app=" & url, 1, False
If Err.Number <> 0 Then
  Err.Clear
  sh.Run "chrome --app=" & url, 1, False
  If Err.Number <> 0 Then
    Err.Clear
    sh.Run url, 1, False
  End If
End If

Function Ready()
  Dim http
  Ready = False
  On Error Resume Next
  Set http = CreateObject("MSXML2.ServerXMLHTTP.6.0")
  http.setTimeouts 1000, 1000, 1000, 1000
  http.Open "GET", "http://127.0.0.1:3000/api/auth/status", False
  http.Send
  If Err.Number = 0 Then
    If http.Status = 200 Then Ready = True
  End If
  On Error GoTo 0
End Function
