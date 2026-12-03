# Storage memo: stay relational for these four reports

**To:** Dr Efua Mensah  **From:** Yaw Asiamah  **Date:** 2026-12-03

## Recommendation

Keep the reporting layer in the relational database you already run, and do not move the clinical system to a document database. Neither the "add indexes to the clinical database" camp nor the "move to MongoDB" camp solves the problem you have: reports and bedside care competing for the same system. A separate reporting layer does.

## What the data and the questions are like

Your records are tightly connected: a visit belongs to a patient and a provider, has diagnoses, procedures and bills. All four questions cut across those links (visits by specialty and month, diagnoses with procedures, a patient's next visit, bills by specialty) and need exact counts that someone will be judged on. Leadership will also ask questions nobody has thought of yet.

## Why that points to relational storage

A document store is fast when you fetch or save one whole record at a time by its key, such as one patient's chart. It is weak when the question crosses many records in a way the designer did not plan for, which is what reporting is. The reporting layer we built is already "shaped for the questions", the main idea document stores borrow, but it keeps exact joins and totals. For the other answer to be right, your reports would need to be about single records fetched by key, or your data would need no reliable links between records. Neither is true.

On the indexes camp: we tested it on a copy. Indexes bring the readmission report from not finishing to 4 to 15 seconds, but a well-written report with no indexes at all is faster (3.47 to 14.02 seconds). So indexes fix a badly written report, not the problem. They do not speed up the other three reports, and they add 67 to 201 MB of indexes that the bedside system would have to update on every new visit and bill.

## Where a document or key-value store would fit

- **Cached report output:** the finished answer to a common report, stored under one key and shown instantly.
- **Semi-structured clinical documents:** free-text notes or device readings with no fixed shape.
- **An append-only audit log** of who viewed which report.

Your current database can already store flexible documents in a single column, so even these do not need a new product this year.

## A note on "eventual consistency"

Distributed document stores often accept a write before every copy has it, so a reader can briefly see an old value. For a shopping basket that is fine; for a clinical record or a penalty figure it is a conversation with compliance. On one server, as now, this trade-off does not arise.

## What I could not verify

I have not tested a document database on this data; the recommendation rests on the shape of the questions and on the measured results of the relational design. I also have not tested at ten times today's volume.