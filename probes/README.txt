AdiLabs probes - checks what the office laptop allows. They change nothing outside
%LOCALAPPDATA%\AdiLabsProbe and need no admin rights.

1. Unzip this folder anywhere (for example Documents\probes).
   If Windows asks "Do you want to run this file?", choose Run.
2. Double-click, one after the other, and take a photo after each says "Press any key":
     1-Machine.cmd   programs, proxy, which websites are reachable           (about 1 minute)
     2-Python.cmd    private Python environment, package installs, local web page (3-8 minutes)
     3-Gemini.cmd    Google sign-in for programs, which Gemini models answer   (1-3 minutes)
   3-Gemini.cmd may open a browser to sign in with the office Google account the first time.
   To try another region: open PowerShell in this folder and run  .\3-Gemini.cmd us-central1
3. If a window has scrolled, scroll up and take a second photo.
   Each result is also saved as text in %LOCALAPPDATA%\AdiLabsProbe\probe1_machine.txt,
   probe2_python.txt, probe3_gemini.txt - send those instead of photos if you can.

Nothing is sent anywhere except: small test requests to the listed websites, pip/npm downloads,
and a few one-line test prompts to Gemini. No passwords or tokens are printed; the Google
project name is shown only by its first 4 letters.
Clean up afterwards: delete the folder %LOCALAPPDATA%\AdiLabsProbe
