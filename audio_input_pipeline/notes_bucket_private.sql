-- Make the lecture-notes bucket PRIVATE (generated .docx files).
--
-- Until now the bucket was public: anyone with a note's link
--   .../storage/v1/object/public/lecture-notes/<user_id>/<session_id>_notes.docx
-- could download it, without logging in, forever.
--
-- After this, downloads only work through the backend:
--   GET /api/v1/notes/{session_id}/docx-link  (checks the user owns the session,
--   returns a signed link that expires after 5 minutes)
--
-- RUN THIS ONLY AFTER the new backend AND the new app build are in use.
-- Older app builds open the public link directly; it stops working once this runs.
--
-- Supabase dashboard -> SQL Editor -> paste -> Run. Safe to run twice.

UPDATE storage.buckets
SET public = false
WHERE id = 'lecture-notes';

-- Check: should return  lecture-notes | false
SELECT id, public FROM storage.buckets WHERE id = 'lecture-notes';

-- Rollback (makes the old public links work again):
--   UPDATE storage.buckets SET public = true WHERE id = 'lecture-notes';
