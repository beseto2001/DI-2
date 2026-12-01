-- =====================================================================
-- 00_preprocessing.sql | Amazon 추천 시스템 과제 - 공통 전처리 (DuckDB)
-- 실행 환경: 모두의연구소 SQL 실습창 (브라우저 DuckDB, 스키마 amazon_lab)
--   https://aic-data.aiffel.io/sql-lab?schema=amazon_lab
--   STEP 1~4 를 순서대로 하나씩 실행 (Shift+Enter)
--   STEP 0 은 실습창에 amazon 테이블이 이미 있으므로 생략, 로컬 재현 시에만 사용:
--   duckdb amazon.duckdb < 00_preprocessing.sql
-- =====================================================================


-- ---------------------------------------------------------------------
-- STEP 0. 원본 불러오기 (로컬 재현용, 실습창에서는 생략)
--   all_varchar = true: 모든 컬럼을 문자열로 읽음 ('|' 평점, '₹1,099' 등이 깨지지 않게)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE amazon AS
SELECT * FROM read_csv('amazon.csv', header = true, all_varchar = true);


-- ---------------------------------------------------------------------
-- STEP 1. 원본 상태 점검
--   기대값: total_rows 1465 / unique_products 1351 / bad_rating 1 / null_rating_count 2
-- ---------------------------------------------------------------------
SELECT
  COUNT(*)                                          AS total_rows,
  COUNT(DISTINCT product_id)                        AS unique_products,
  COUNT(*) FILTER (WHERE TRY_CAST(rating AS DOUBLE) IS NULL) AS bad_rating,
  COUNT(*) FILTER (WHERE rating_count IS NULL)      AS null_rating_count
FROM amazon;


-- ---------------------------------------------------------------------
-- STEP 2. 정제된 상품 테이블
--   1) 문자열 → 숫자 (₹ , % 제거). DuckDB는 regexp_replace에 'g' 플래그가 있어야 전부 치환됨
--   2) 평점 '|' 1행 제외, rating_count 결측은 0
--   3) product_id 중복: 평점 수(rating_count)가 더 많은 행을 남김 (같으면 review_id 순으로 고정해 결과가 매번 같게)
--   4) 파생 컬럼: 카테고리 계층, 브랜드, 변형 상품 대표 여부
--   ※ DuckDB 리스트 인덱스는 1부터 시작, [-1]은 마지막 원소
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE products AS
WITH typed AS (
  SELECT
    product_id,
    product_name,
    category,
    TRY_CAST(regexp_replace(discounted_price, '[₹,]', '', 'g') AS DOUBLE)  AS discounted_price,
    TRY_CAST(regexp_replace(actual_price,     '[₹,]', '', 'g') AS DOUBLE)  AS actual_price,
    TRY_CAST(replace(discount_percentage, '%', '') AS DOUBLE)              AS discount_pct,
    TRY_CAST(rating AS DOUBLE)                                             AS rating,
    COALESCE(TRY_CAST(replace(rating_count, ',', '') AS INTEGER), 0)      AS rating_count,
    about_product,
    user_id,
    review_id,
    review_title,
    review_content
  FROM amazon
),
dedup AS (
  SELECT *
  FROM typed
  WHERE rating IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY rating_count DESC, review_id) = 1
)
SELECT
  *,
  -- 카테고리 계층
  string_split(category, '|')                    AS category_path,
  string_split(category, '|')[1]                 AS category_top,
  string_split(category, '|')[-1]                AS category_leaf,
  len(string_split(category, '|'))               AS category_depth,
  -- 브랜드 (상품명 첫 단어, 소문자) - 탐색용, 현재 추천에는 미사용
  lower(string_split(product_name, ' ')[1])      AS brand,
  -- 리뷰 샘플 수
  len(string_split(review_id, ','))              AS n_sample_reviews,
  -- 변형 상품 대표 여부: 리뷰 세트가 완전히 같은 상품(색상·용량 변형) 중 평점 수가 가장 많은 1개만 TRUE
  ROW_NUMBER() OVER (PARTITION BY review_id ORDER BY rating_count DESC, product_id) = 1 AS is_variant_rep
FROM dedup;


-- ---------------------------------------------------------------------
-- STEP 3. 유저-상품 테이블 (추천 시스템 5 협업 필터링용, 변형 대표 상품만)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TABLE user_product AS
SELECT DISTINCT product_id, trim(u) AS user_id
FROM (
  SELECT product_id, unnest(string_split(user_id, ',')) AS u
  FROM products
  WHERE is_variant_rep
);


-- ---------------------------------------------------------------------
-- STEP 4. 결과 검증
--   기대값: products 1350 / variant_reps 1188 / null_prices 0 /
--           user_product_pairs 9315 / users 9038
-- ---------------------------------------------------------------------
SELECT
  (SELECT COUNT(*) FROM products)                                   AS products,
  (SELECT COUNT(*) FILTER (WHERE is_variant_rep) FROM products)     AS variant_reps,
  (SELECT COUNT(*) FILTER (WHERE actual_price IS NULL OR discounted_price IS NULL)
     FROM products)                                                 AS null_prices,
  (SELECT COUNT(*) FROM user_product)                               AS user_product_pairs,
  (SELECT COUNT(DISTINCT user_id) FROM user_product)                AS users;
