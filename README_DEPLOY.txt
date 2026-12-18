CRIMSON CHEATS PANEL — Render deploy kit
========================================

What this kit is
----------------
The full panel (app.py, br_engine.py, guest_generator.py, templates, assets,
protobuf modules, users.json) plus everything Render needs to run it:

  Dockerfile        python:3.11-slim + all deps
  entrypoint.sh     starts the panel, links writable data to the disk,
                    routes Render's $PORT to the port the panel really binds
  portproxy.py      tiny TCP forwarder (no deps) used by entrypoint.sh
  render.yaml       Blueprint: plan, region, disk, env vars
  requirements.txt  fixed list (jinja2 + aiohttp-jinja2 were missing upstream)

app.py and br_engine.py are byte-identical to the original. They must stay
that way: the shield hashes its own file (pin 5a3b27099730b113) and prints
TAMPERED / refuses to boot if a single byte changes. That is also why the port
forwarder exists instead of editing the listen port in the source.


Plan reality check (read this first)
------------------------------------
Render FREE does not work for this panel:

  * free web services sleep after 15 minutes without traffic -> every running
    squad dies, the panel has to cold-start again (30-60 s) on next visit
  * free tier has NO persistent disk -> users.json / accounts.json / credits /
    guest accounts are wiped on every restart and redeploy
  * 512 MB RAM -> 1 squad is tight, 4 bots on one instance will OOM

Use Starter ($7/mo) + 1 GB disk ($0.25/mo) = ~$7.25/mo. That runs 24/7 with
state intact.

Region: pick Singapore (lowest ping to FF India/BD/ME game servers).
Outbound from Render is unrestricted (only SMTP ports 25/465/587 are blocked),
so the game protocol traffic works.

Biggest practical risk is not the host, it is the IP: Render egress IPs are
shared datacenter ranges and Garena flags a lot of them. If guest login starts
returning region/reject errors, that is the IP being burned, not the code.


Deploy (5 minutes, dashboard method)
------------------------------------
1. Put this folder in a private GitHub repo. Easiest: create the repo on
   github.com -> "uploading an existing file" -> drag the whole folder in ->
   Commit. (Do not upload the .zip itself, unzip first.)
2. Render dashboard -> New + -> Web Service -> "Build and deploy from a Git
   repository" -> pick that repo.
3. Runtime: Docker. Dockerfile path: ./Dockerfile. Region: Singapore.
   Instance type: Starter.
4. Create the service, wait for the first build (3-5 min).
5. Service -> Disks -> Add Disk:
       Name: panel-data
       Mount path: /data
       Size: 1 GB
   Save (this triggers one redeploy).
6. Open the URL Render gives you (https://<name>.onrender.com).
   Login: admin / SHUVO5600

If you prefer the Blueprint route: push render.yaml as well, then
New + -> Blueprint -> pick the repo. Render creates the service, disk, env vars
and health check from the file in one go.


What happens on boot
--------------------
  [entrypoint] starting panel (PORT=10000, DATA=/data)
  [entrypoint] panel pid=...
  [entrypoint] panel listening on 127.0.0.1:<real port>
  [proxy] 0.0.0.0:10000 -> 127.0.0.1:<real port>

Watch those lines in Render -> Logs. If it ends with "never opened a listening
port", the last 60 lines of the panel's own output are printed right below -
send me that block and I will adjust the entrypoint, no source touching needed.


Persistent data
---------------
entrypoint.sh symlinks these into /data on first boot, so redeploys keep them:
  users.json  accounts.json  coupons.json  notices.json  settings.json
  tokens.json sessions.json  guilds.json   history.json  logs/

Anything the panel writes under a different name will not survive a redeploy -
tell me the filename and I add it to the list in entrypoint.sh.

users.json in this kit still has your two accounts:
  admin  -> password SHUVO5600 (sha256 scheme, unchanged)
  jxe    -> credits and 28 guild history entries intact


Honest limits
-------------
* I cannot execute this on my side; the build itself is what Render runs. First
  build errors, if any, show in Render -> Logs -> Build.
* The panel talks to Garena from Render's IP, not from your VPS. If the OB56
  guest registration needs a residential/regional IP, no VPS-style host helps
  either - that is a pool problem inside guest_generator.py, not a hosting one.
* No domain is set up here. Once it is live, Render -> Settings -> Custom Domain
  gives you the CNAME; add it and it is https automatically.
