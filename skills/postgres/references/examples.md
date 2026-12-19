# PostgreSQL: examples

Companion to `postgres/SKILL.md`.

## App user table

```sql
CREATE TABLE app_user (
  user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email TEXT NOT NULL,
  name TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX ON app_user (LOWER(email));
CREATE INDEX ON app_user (created_at);
```

## Sales order with FK index

```sql
CREATE TABLE sales_order (
  order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  user_id BIGINT NOT NULL REFERENCES app_user(user_id) ON DELETE RESTRICT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','paid','shipped','canceled')),
  total NUMERIC(10,2) NOT NULL CHECK (total > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX ON sales_order (user_id);
CREATE INDEX ON sales_order (created_at);
CREATE INDEX ON sales_order (status) WHERE status = 'pending';
```

## Queue processing with SKIP LOCKED

```sql
UPDATE job
SET status = 'processing', worker_id = $1, started_at = now()
WHERE id = (
  SELECT id FROM job
  WHERE status = 'pending'
  ORDER BY created_at
  LIMIT 1
  FOR UPDATE SKIP LOCKED
)
RETURNING *;
```

## Full-text search

```sql
ALTER TABLE article ADD COLUMN search_vector TSVECTOR
  GENERATED ALWAYS AS (
    to_tsvector('english', coalesce(title,'') || ' ' || coalesce(content,''))
  ) STORED;

CREATE INDEX ON article USING GIN (search_vector);

SELECT title, ts_rank(search_vector, query) AS rank
FROM article, to_tsquery('english', 'postgresql & performance') query
WHERE search_vector @@ query
ORDER BY rank DESC;
```
