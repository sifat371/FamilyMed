# Measuring prescription reading

`make_set.py` makes prescriptions with exact known answers. `measure.py` runs the server's own reading code on them and counts what the user would see, above all **wrong values shown as certain**, which must be zero.

The pages use handwriting fonts, which are far easier than a real doctor's hand. **Never quote these scores as accuracy on real prescriptions.** Published tests on real ones are sobering: the best of 20 models identified 35% of medicines, and the small model used here 9% (Egypt, arXiv 2612.11437).

## Result on the 48 held-out pages, 199 medicines (2026-12-28, Qwen3-VL-2B Q4)
| | Bare model | With our rules |
|---|---|---|
| Wrong value shown as certain | 72 | 1, then 0 after food timing also became a question |
| Right medicine among the first 3 | 96% | 97% |
| Dose right | 86% | 88% (hand-written Bangla: 67%) |
| Days right | 92% | 95% |
| Lines that are not medicines | 17 | 6 |
| Medicines missed | 0 | 0 |

The model called all 199 doses "clear", although 27 were wrong, so its own word is not used. These pages have now been looked at: make new ones before judging the next version.

## Does it help to read twice? (2026-12-28, 120 new pages, 485 medicines)
No. `agree.py` compares two saved runs. Two different small models agreed on 193 doses, and 2 of those were wrong. The same model on a smaller copy agreed on 406, and 10 were wrong. So agreement never removes a question. The rule was fixed before the pages were made.

`make_set.py OUT_DIR NAME 30` makes a new set. These 120 pages have now been scored once: use new ones for the next version.

**Always start llama.cpp with `--cache-ram 0` for this work.** By default it keeps up to 8 GB of earlier pages in memory.
