-- =============================================================================
-- POSTGRESQL EXTENSIONS INITIALIZATION
-- =============================================================================
-- This script creates necessary PostgreSQL extensions for the application
-- =============================================================================

\c jobmatch_dev;

-- UUID generation extension
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- Full-text search and trigram matching for better search capabilities
CREATE EXTENSION IF NOT EXISTS "pg_trgm";

-- GIN indexes for better JSON and array performance
CREATE EXTENSION IF NOT EXISTS "btree_gin";

-- Advanced text search capabilities
CREATE EXTENSION IF NOT EXISTS "unaccent";

-- Database link for cross-database operations (if needed)
-- Note: dblink may not be available in all PostgreSQL distributions
-- CREATE EXTENSION IF NOT EXISTS "dblink";

-- Fuzzy string matching
CREATE EXTENSION IF NOT EXISTS "fuzzystrmatch";

-- Additional crypto functions
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- JSON functions and operators (usually built-in for PostgreSQL 12+)
-- CREATE EXTENSION IF NOT EXISTS "jsonb_plpython3u";

-- Switch to test database and create same extensions
\c jobmatch_test;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gin";
CREATE EXTENSION IF NOT EXISTS "unaccent";
CREATE EXTENSION IF NOT EXISTS "fuzzystrmatch";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- Switch back to main database
\c jobmatch_dev;

-- =============================================================================
-- CUSTOM FUNCTIONS FOR TEXT PROCESSING
-- =============================================================================

-- Function to normalize text for better matching
CREATE OR REPLACE FUNCTION public.normalize_text(input_text TEXT)
RETURNS TEXT AS $$
BEGIN
    RETURN LOWER(TRIM(unaccent(input_text)));
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Function to calculate text similarity
CREATE OR REPLACE FUNCTION public.text_similarity(text1 TEXT, text2 TEXT)
RETURNS REAL AS $$
BEGIN
    RETURN similarity(normalize_text(text1), normalize_text(text2));
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Function to extract keywords from text
CREATE OR REPLACE FUNCTION public.extract_keywords(input_text TEXT, max_keywords INTEGER DEFAULT 10)
RETURNS TEXT[] AS $$
DECLARE
    keywords TEXT[];
    word TEXT;
    clean_text TEXT;
BEGIN
    -- Clean and normalize the input text
    clean_text := normalize_text(input_text);
    
    -- Split into words and filter common stop words
    SELECT ARRAY_AGG(word) INTO keywords
    FROM (
        SELECT DISTINCT unnest(string_to_array(clean_text, ' ')) AS word
        WHERE length(unnest(string_to_array(clean_text, ' '))) > 2
        AND unnest(string_to_array(clean_text, ' ')) NOT IN (
            'the', 'and', 'or', 'but', 'in', 'on', 'at', 'to', 'for', 'of', 
            'with', 'by', 'from', 'up', 'about', 'into', 'through', 'during',
            'before', 'after', 'above', 'below', 'between', 'among', 'under',
            'over', 'is', 'are', 'was', 'were', 'be', 'been', 'being',
            'have', 'has', 'had', 'do', 'does', 'did', 'will', 'would',
            'could', 'should', 'may', 'might', 'must', 'can', 'this', 'that',
            'these', 'those', 'i', 'you', 'he', 'she', 'it', 'we', 'they'
        )
        ORDER BY length(unnest(string_to_array(clean_text, ' '))) DESC
        LIMIT max_keywords
    ) t;
    
    RETURN COALESCE(keywords, ARRAY[]::TEXT[]);
END;
$$ LANGUAGE plpgsql IMMUTABLE;

DO $$
BEGIN
    RAISE NOTICE 'PostgreSQL extensions initialized successfully!';
    RAISE NOTICE 'Available extensions: uuid-ossp, pg_trgm, btree_gin, unaccent, fuzzystrmatch, pgcrypto';
    RAISE NOTICE 'Custom functions created: normalize_text, text_similarity, extract_keywords';
END
$$;