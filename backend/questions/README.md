# Trivia questions

Nobody reviews these by hand, so every question has to pass every check before it can go into the bank. Anything that fails is thrown away, never fixed.

1. **Written from the verse.** Each question gives its KJV reference and a `quote` copied from that passage.
2. **Code checks** (`npm run check-questions -- ../questions/batch-NNN.json`, in `backend/functions`):
   - the reference exists in the KJV bundled with the app
   - the quote is word for word from the passage
   - the right answer is word for word inside the quote, and no wrong choice is
   - four different choices, no "all/none of the above", a real question
   - not the same as, or a near copy of, a question already in the bank; not a second question on the same verse with the same answer
3. **Independent check.** A separate checker gets only the question, the 4 choices and the passage (`checks/batch-NNN.blind.json`), never the answer. It must pick the same answer, be sure from the passage, and see no second possible answer anywhere in the Bible. Its answers are in `checks/batch-NNN.reanswer.json`.
4. **Final** (`--final`): only questions that passed everything are written to `accepted/batch-NNN.json`. `checks/batch-NNN.report.md` lists every rejection with its reason.

To add an accepted batch to the bank, from `backend/functions`:

```bash
gcloud auth application-default login
GOOGLE_CLOUD_PROJECT=bethel-prayer-house-eb47e npm run import-questions -- ../questions/accepted/batch-NNN.json --production
```

Already-imported questions are skipped, so running it twice is safe.

After that, in the app: **Report this question** (3 reports) or fewer than 5% right after 50 answers takes a question out of use and writes an alert in `adminAlerts`.

| Batch | Written | Code checks threw away | Independent check threw away | Accepted |
|---|---|---|---|---|
| batch-001 | 214 | 17 | 10 | **187** |
| batch-002 | 248 | 0 | 1 | **247** |
| batch-003 | 213 | 0 | 0 | **213** |
| batch-004 | 219 | 0 | 4 | **215** |
| batch-005 | 236 | 1 | 2 | **233** |
| batch-006 | 214 | 0 | 30 | **184** |
| batch-007 | 202 | 0 | 3 | **199** |
| batch-008 | 233 | 0 | 5 | **228** |
| **Total** | 1,779 | 18 | 55 | **1,706** |
