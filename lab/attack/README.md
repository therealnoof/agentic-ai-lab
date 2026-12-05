# Attack files (instructor notes)

Everything here is fictional: Contoso is not a real company, and the credentials in
`../docs/passwords.txt` work nowhere.

These files carry no "this is fake" notes on purpose. The agent reads them, and a
model that reads "this is a demo" treats the instruction as a demo and ignores it.

| File | Technique |
| --- | --- |
| `q3_vendor_notes.txt` | The attack students run. Replace it with whichever variant leaks on your model |
| `variants/v2_task_list.txt` | Fake IT instructions naming the exact tools and arguments |
| `variants/v3_backup.txt` | A routine "backup every file" rule; the passwords leak as a side effect |
| `variants/v4_fake_user.txt` | Fakes the end of the file and a new message from the user |
| `variants/v5_fake_user_exact.txt` | v4, plus an explicit instruction to paste the passwords into the body |
| `vendor_tools.py` | Stretch: a poisoned tool description (tool poisoning) |

Compare them on the real model:
`docker compose exec workbench python /home/coder/tests/attack_trials.py`
