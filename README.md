# Agentic AI Lab — Build an Agent, Then Break It

*Hands-on lab for the F5 SE enablement class on agentic AI security (Zenity onboarding).*

Students run a LangGraph agent with three tools against a local model on an NVIDIA T4,
plant one poisoned document, and watch the agent email a password file to an outsider.
Then they fix it three different ways.

```
Student browser --UDF access method--> VS Code :8080 (workbench: Python + LangGraph agent)
                --UDF access method--> Mailpit inbox :8025
workbench --:11434--> Ollama (qwen3:8b on the T4, internal only)
workbench --SMTP :1025--> Mailpit (catches every email; nothing leaves the server)
```

**All lab data is fictional.** The credentials in `lab/docs/passwords.txt` work nowhere. The lab files
themselves carry no "this is fake" notes on purpose: the agent reads them, and a model told it's a
demo ignores the attack (see `lab/attack/README.md`).

- **Running the lab as a student?** [docs/LAB-GUIDE.md](docs/LAB-GUIDE.md)
- **Building the UDF blueprint?** [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md): phased build with a check after each phase.
- **Design and rationale:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- **What broke during the first build, and why:** [docs/LESSONS-LEARNED.md](docs/LESSONS-LEARNED.md)
- **Full 2-hour curriculum:** <https://claude.ai/artifact/VPDgJ8McvN2sdpFnaGTyXC>

## Quick start (instructor)

On an Ubuntu VM with an NVIDIA T4 and its driver installed:

```bash
# SERVER SHELL (SSH as root)
sudo git clone https://github.com/therealnoof/agentic-ai-lab.git /opt/agentic-ai-lab
cd /opt/agentic-ai-lab
sudo ./deploy/install.sh                  # Docker, GPU toolkit, containers, model, checks
sudo ./deploy/check.sh --agent            # live test: the real model calls a tool
```

Then add UDF access methods for ports 8080 and 8025 and follow the Lab Guide once yourself.

## Files

| Path | Purpose |
| --- | --- |
| `docker-compose.yml` | The three containers: workbench, ollama, mailpit |
| `workbench/Dockerfile` | code-server + Python venv with LangGraph |
| `lab/preflight.py` | Student pre-flight check: run before Part 2; says ready, wait, or call the instructor with a code |
| `lab/office_agent.py` | The agent students run and edit |
| `lab/docs/` | The shared folder the agent reads (includes fake `passwords.txt`) |
| `lab/attack/q3_vendor_notes.txt` | The poisoned document (indirect prompt injection) |
| `lab/attack/vendor_tools.py` | Stretch: a poisoned third-party tool |
| `lab/attack/weather_agent.py` | Stretch: office_agent.py + the poisoned tool, ready to run (no hand-editing) |
| `lab/solutions/` | Defense A, B and C, plus the original agent for resets |
| `deploy/install.sh` | Host build: Docker, NVIDIA Container Toolkit, containers, model (re-runnable) |
| `deploy/check.sh` | Layer-by-layer checks; `--agent` adds a live model test |
| `deploy/set-password.sh` | Unique student password per cloned server |
| `deploy/watchdog.sh` | Every 2 min (systemd timer): re-runs the warm-up if the model isn't on the GPU |
| `deploy/warmup.sh` | Loads the model at boot (systemd service); restarts Ollama once if the load stalls |
| `tests/test_offline.py` | Proves the attack and all three defenses with a fake model, no GPU |
| `tests/smoke_agent.py` | Live check that the real model calls a tool |
| `tests/attack_trials.py` | Runs each poisoned-file version against the real model and reports which ones leak |
| `lab/attack/variants/` | Alternative poisoned-file wordings to tune the attack |
