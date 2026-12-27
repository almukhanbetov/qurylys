-- Catalog 2.0 rollback after the template import: takes the imported templates
-- out of use without deleting anything (docs/plans/catalog-2.0/stage-11.md, 4).
--
-- Dry run (default, nothing is written):
--   psql -XAt -F' | ' -v ON_ERROR_STOP=1 -f catalog-v2-templates-off.sql
-- Apply (only by a separate decision, after a backup):
--   psql -XAt -F' | ' -v ON_ERROR_STOP=1 -v apply=1 -f catalog-v2-templates-off.sql
--
-- What it does: every active version of a template that `admin import-templates`
-- manages (managed = 'import') becomes archived. A category without an active
-- version has no form template; cards and requests keep their version and open
-- as before (templates.Load reads archived versions). Templates made in the
-- interface (managed = 'manual') are not touched. A later import publishes the
-- same templates again as the next version.
-- Prints numbers only. It does not change migrations, cards, offers or users.
\set ON_ERROR_STOP 1
\if :{?apply}
\else
\set apply 0
\endif

BEGIN;
SET LOCAL lock_timeout = '5s';
SELECT 'schema version', COALESCE(max(version_id), 0) FROM goose_db_version WHERE is_applied;
SELECT 'imported templates', count(*) FROM attribute_templates WHERE managed = 'import';
SELECT 'active imported versions before', count(*)
FROM attribute_template_versions v JOIN attribute_templates t ON t.id = v.template_id
WHERE t.managed = 'import' AND v.status = 'active';
SELECT 'cards with a template version', count(*) FROM products WHERE template_version_id IS NOT NULL;
SELECT 'requests with a template version', count(*) FROM catalog_requests WHERE template_version_id IS NOT NULL;

UPDATE attribute_template_versions v SET status = 'archived'
FROM attribute_templates t
WHERE t.id = v.template_id AND t.managed = 'import' AND v.status = 'active';

SELECT 'active imported versions after', count(*)
FROM attribute_template_versions v JOIN attribute_templates t ON t.id = v.template_id
WHERE t.managed = 'import' AND v.status = 'active';
SELECT 'categories with an active template', count(DISTINCT ct.category_id)
FROM category_templates ct JOIN attribute_template_versions v ON v.template_id = ct.template_id AND v.status = 'active';

\if :apply
COMMIT;
SELECT 'result', 'APPLIED';
\else
ROLLBACK;
SELECT 'result', 'DRY RUN: nothing changed (add -v apply=1 to apply)';
\endif
