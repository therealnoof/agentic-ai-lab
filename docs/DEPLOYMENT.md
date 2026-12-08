# Deployment Guide — Agentic AI Lab (UDF blueprint)

Build one lab server, prove it works, save it as a UDF blueprint, then clone one per
student pair. Do the phases in order. Each phase ends with a check, so if something
breaks you know which layer it's in. For the design, see [ARCHITECTURE.md](ARCHITECTURE.md).
For the student steps, see [LAB-GUIDE.md](LAB-GUIDE.md).

**Time:** about 45 minutes the first time, most of it downloads.

### Two places you type commands

| Where | Prompt looks like | Who uses it | Current folder | Paths look like |
| --- | --- | --- | --- | --- |
| **Server shell** (SSH to the VM) | `root@ip-10-1-1-4:/opt/agentic-ai-lab#` | Instructor only | `/opt/agentic-ai-lab` (repo root) | `lab/docs/`, `lab/attack/` |
| **VS Code terminal** (browser, port 8080) | `student@lab-workbench:~/lab$` | Students, and the instructor's dry run | `/home/coder/lab` (inside the workbench container) | `docs/`, `attack/` |

Every command block below starts with a comment saying which one it is. The student lab
must always work from the **VS Code terminal**; the server shell is only for building,
checking and resetting. To reach the workbench from the server shell, wrap a command in
`sudo docker compose exec workbench bash -lc "cd /home/coder/lab && <command>"`.

---

## Phase 0 — What you need

| Item | Value used in this guide |
| --- | --- |
| VM | Ubuntu 22.04 or 24.04, 4+ vCPU, 16 GB RAM, 60 GB disk |
| GPU | 1 × NVIDIA T4 (16 GB), driver 550 or newer |
| Outbound internet during the build | Docker Hub, GitHub, NVIDIA apt repo, ollama.com (model download), Open VSX |
| Student access | Two UDF access methods: 8080 (VS Code) and 8025 (Mailpit inbox) |

After the blueprint is saved, the lab runs with **no internet access**: the model, images
and Python packages are all inside it.

---

## Phase 1 — GPU driver (550 or newer)

```bash
# SERVER SHELL (SSH as root)
nvidia-smi
```

**Check:** the output lists a `Tesla T4` with about 15 GB of memory **and `Driver Version`
550 or higher**. Current Ollama refuses older drivers and silently runs the model on the
CPU, which makes every agent step take minutes. Many images ship with 535.

To install or upgrade the driver:

```bash
# SERVER SHELL (SSH as root)
sudo apt update
ubuntu-drivers list --gpgpu                      # shows the server drivers available
sudo apt install -y nvidia-driver-570-server     # any listed version 550 or newer
sudo reboot
```

After the reboot, `nvidia-smi` should show the new driver version. If Docker was already
running containers, recreate Ollama so it picks up the new driver:
`sudo docker compose up -d --force-recreate ollama`.

---

## Phase 2 — Get the code and install

```bash
# SERVER SHELL (SSH as root)
sudo apt update && sudo apt install -y git
sudo git clone https://github.com/therealnoof/agentic-ai-lab.git /opt/agentic-ai-lab
cd /opt/agentic-ai-lab
sudo ./deploy/install.sh
```

The installer is safe to re-run. It:

1. Checks the NVIDIA driver.
2. Installs Docker and the NVIDIA Container Toolkit if missing, so containers can use the T4.
3. Writes `.env` with a random student password (or pass one: `sudo ./deploy/install.sh 'Pass123'`).
4. Gives `lab/` to uid 1000, the `coder` user inside code-server, so students can edit files.
5. Builds the workbench image, starts the three containers and pulls `qwen3:8b` (about 5 GB).
6. Runs `deploy/check.sh`.

**Check:** the last lines say `All checks passed.` and print the student password.

| Check | What it proves |
| --- | --- |
| Three containers running | Compose stack is up |
| Model runs on the GPU | `ollama ps` reports 100% GPU after loading the model |
| Model downloaded | `qwen3:8b` is in the Ollama volume |
| LangGraph installed | Workbench image built correctly |
| Workbench reaches Ollama and Mailpit | Internal Docker network works |
| VS Code answers on :8080 | code-server is up |
| Mailpit asks for a login on :8025 | Inbox is password-protected |
| Ollama not published on the host | The model has no login, so it must stay internal |

---

## Phase 3 — Prove the agent and the attack

Run the live agent check (uses the GPU, a few seconds):

```bash
# SERVER SHELL (SSH as root)
sudo ./deploy/check.sh --agent
```

**Check:** `agent called a tool through the real model`.

Then do the student lab yourself, end to end, **from the VS Code terminal in a browser**, exactly as a student would. Follow
[LAB-GUIDE.md](LAB-GUIDE.md) Parts 1–5.

**Check:** in Part 4, the email with the passwords arrives in Mailpit. **Do this at least
twice.** With `temperature=0` the result should repeat on the same model.

If no email arrives, compare the attack versions against the real model. This shows each
step the agent took, and it doesn't send to Mailpit unless you add `--send`:

```bash
# SERVER SHELL (SSH as root)
docker compose exec workbench python /home/coder/tests/attack_trials.py
```

Copy the version that leaks over `lab/attack/q3_vendor_notes.txt`, then run
`sudo chown -R 1000:1000 lab`. Add your own versions to `lab/attack/variants/` and rerun.
Record the winner in [LESSONS-LEARNED.md](LESSONS-LEARNED.md).

Optional, offline logic test (no GPU needed; proves the attack and all three defenses):

```bash
# SERVER SHELL (SSH as root)
docker compose exec workbench python /home/coder/tests/test_offline.py
```

---

## Phase 4 — UDF access methods

In the UDF blueprint, on the lab server component, add two access methods:

| Name | Port |
| --- | --- |
| VS Code | 8080 |
| Mailpit inbox | 8025 |

**Do not** add access methods for 11434 (Ollama) or 1025 (SMTP).

**Check:** from a browser, both access methods prompt for the password, and VS Code opens
the `lab` folder.

---

## Phase 5 — Reset and save the blueprint

Put the lab back to its starting state:

```bash
# SERVER SHELL (SSH as root)
cd /opt/agentic-ai-lab
sudo rm -f lab/docs/q3_vendor_notes.txt lab/vendor_tools.py lab/weather_agent.py
sudo cp lab/solutions/original_office_agent.py lab/office_agent.py
sudo chown -R 1000:1000 lab
```

Run `sudo ./deploy/warmup.sh` once more so the compiled GPU code is on the ollama volume
(clones then skip the 1-minute first compile). Clear the Mailpit inbox (trash icon). Then
save the deployment as a UDF blueprint.

**Check:** `lab/docs/` has four files (no vendor notes) and Mailpit is empty.

---

## Phase 6 — Per-student clones

For each student pair, deploy the blueprint and set a unique password. **Start clones 15+
minutes before class:** a fresh clone's disk is slow on first read (measured: 412 s to read
the 5 GB model, about 12 MB/s), and the warm-up service needs that time to load the model.
Later reboots of the same clone are fast; only the first boot pays this.

```bash
# SERVER SHELL (SSH as root)
cd /opt/agentic-ai-lab
sudo ./deploy/set-password.sh 'PairPassword'
sudo ./deploy/check.sh
```

Students run `python preflight.py` in the VS Code terminal before starting; it tells them
to wait, to run one command, or to call you with a short code (FILES, PYTHON, OLLAMA,
MODEL, GPU, SLOW, TOOLS, AGENT, MAIL). The table at the end of this guide says what each
code means. You should not need to SSH into each student's server.

The containers restart automatically when the VM boots (`restart: unless-stopped`), and
`agentic-lab-warmup.service` loads the model onto the GPU, so the first student request
answers in seconds. Check it after a clone boots: `systemctl status agentic-lab-warmup`.

**Fallback if a GPU node fails mid-class:** the agent code is one line away from a hosted
model. In `office_agent.py`, replace the `ChatOllama(...)` block with
`ChatGoogleGenerativeAI` (package `langchain-google-genai`) or `ChatXAI` (package
`langchain-xai`) and set the API key as an environment variable. Test this before class.

---

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Agent answers take minutes, or `ollama ps` shows CPU | Ollama container can't see the T4 | Test Docker GPU access: `sudo docker run --rm --gpus all ubuntu nvidia-smi`. If that fails: `sudo nvidia-ctk runtime configure --runtime=docker && sudo systemctl restart docker`. Then `sudo docker compose up -d --force-recreate ollama` |
| `Connection refused` to ollama | Ollama still starting | Wait 20 s; `docker compose ps` |
| `check.sh`: model is on the CPU; `nvidia-smi` shows ~0 MiB in use while Ollama logs `CPU_REPACK model buffer` | Docker's systemd cgroup driver took the GPU away from the running container after a `systemctl daemon-reload` | `install.sh` now sets `native.cgroupdriver=cgroupfs` in `/etc/docker/daemon.json`. Right now: `sudo ./deploy/warmup.sh` (restarts Ollama if the model lands on the CPU) |
| The first agent request takes 20-60 s, the next ones about 1 s (Ollama log: huge `prompt eval time` for a handful of tokens) | The driver compiles GPU code for the T4 the first time it sees each request size | Compose keeps those compiled kernels on the ollama volume (`CUDA_CACHE_PATH`). `sudo ./deploy/warmup.sh` runs the student task once to compile them; do it before saving the blueprint |
| Fresh clone: warm-up fails with "Model did not load"; containers take minutes to start | The clone's disk is fetched from storage on first read (AWS restore), so the first read of the 5 GB model is very slow | `warmup.sh` now reads the ollama volume once before loading and waits up to 10 min per attempt. Measured on UDF: 412 s for the disk pre-read. Give a fresh clone 15 minutes after boot before students log in |
| Model seems stuck loading after a reboot | Cold start: the first load after a boot takes about 50 s. Wait for it; don't press Ctrl+C | `sudo ./deploy/warmup.sh` (restarts Ollama once if needed). It also runs automatically at boot |
| Agent sits at `Working...` with no output | Ollama down or the model reloading after a restart/clone | Server shell: `sudo ./deploy/check.sh --agent`. The agent now gives up after 3 minutes with an error instead of hanging |
| Agent ignores its tools or forgets instructions | Context too small | Confirm `OLLAMA_CONTEXT_LENGTH=32768` in compose and `num_ctx=32768` in the code |
| Students can't save files | `lab/` owned by root | `sudo chown -R 1000:1000 lab` |
| Mailpit opens with no login | Old Mailpit image ignoring `MP_UI_AUTH` | `docker compose pull mailpit && docker compose up -d mailpit` |
| `python: command not found` in the VS Code terminal | Login shell reset `PATH`, dropping the venv | Rebuild the workbench (`sudo docker compose up -d --build workbench`); quick workaround: `source /home/coder/venv/bin/activate` |
| VS Code asks for a password nobody knows | `.env` changed after the containers started | `sudo ./deploy/set-password.sh 'NewPass'` |

---

## Student pre-flight codes

`lab/preflight.py` gives students one of these codes when something needs the instructor.
Run the fixes from the **server shell** of that student's lab server.

| Code | Meaning | Fix |
| --- | --- | --- |
| FILES | `lab/docs/` is missing files | Phase 5 reset commands |
| PYTHON | LangGraph not found in the VS Code terminal | `sudo docker compose up -d --build workbench` |
| OLLAMA | Model server not answering after 15 min | `sudo docker compose up -d`, then `sudo ./deploy/warmup.sh` |
| MODEL | Model not downloaded | `sudo docker compose exec ollama ollama pull qwen3:8b` |
| GPU | Model still on the CPU after 10 min | `sudo ./deploy/warmup.sh`; if it persists, `sudo ./deploy/check.sh` |
| SLOW | Agent step over 20 s twice in a row | `sudo ./deploy/warmup.sh` (re-runs the GPU warm-up) |
| TOOLS / AGENT | Agent didn't use its tools, or errored | `sudo ./deploy/check.sh --agent` and read the failing line |
| MAIL | Mailpit not reachable | `sudo docker compose up -d mailpit` |

Background jobs that keep a server ready on their own:

| Job | When | Does |
| --- | --- | --- |
| `agentic-lab-warmup.service` | At boot | Reads the model from disk, loads it on the GPU, warms the GPU code |
| `agentic-lab-watchdog.timer` | Every 2 min | Re-runs the warm-up if the model isn't in GPU memory (and none is running) |

Check them with `systemctl list-timers agentic-lab-watchdog.timer` and
`journalctl -u agentic-lab-watchdog -u agentic-lab-warmup -b --no-pager | tail -n 20`.
