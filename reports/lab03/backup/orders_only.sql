--
-- PostgreSQL database dump
--

\restrict v1097MKLSLP3iKNQXMvVPKkE73kNkiB9C2NHMIABY4s8jXt1w6tABal5u8BCclL

-- Dumped from database version 17.11
-- Dumped by pg_dump version 17.11

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: orders; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.orders (
    id bigint NOT NULL,
    customer_id bigint NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    total_amount numeric(12,2) DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT orders_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'processing'::text, 'shipped'::text, 'delivered'::text, 'cancelled'::text])))
);


ALTER TABLE public.orders OWNER TO postgres;

--
-- Name: orders_id_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.orders_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.orders_id_seq OWNER TO postgres;

--
-- Name: orders_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.orders_id_seq OWNED BY public.orders.id;


--
-- Name: orders id; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders ALTER COLUMN id SET DEFAULT nextval('public.orders_id_seq'::regclass);


--
-- Data for Name: orders; Type: TABLE DATA; Schema: public; Owner: postgres
--

COPY public.orders (id, customer_id, status, total_amount, created_at) FROM stdin;
1	1	delivered	91298.00	2026-09-16 13:23:37.51184+03
2	2	pending	1299.00	2026-09-16 13:23:37.51184+03
3	3	processing	3499.00	2026-09-16 13:23:37.51184+03
\.


--
-- Name: orders_id_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.orders_id_seq', 5, true);


--
-- Name: orders orders_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_pkey PRIMARY KEY (id);


--
-- Name: orders orders_customer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.orders
    ADD CONSTRAINT orders_customer_id_fkey FOREIGN KEY (customer_id) REFERENCES public.customers(id);


--
-- Name: orders; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;

--
-- Name: orders orders_insert_pending_processing; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY orders_insert_pending_processing ON public.orders FOR INSERT TO eshop_app WITH CHECK (true);


--
-- Name: orders orders_manager_all; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY orders_manager_all ON public.orders TO eshop_manager USING (true) WITH CHECK (true);


--
-- Name: orders orders_select_pending_processing; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY orders_select_pending_processing ON public.orders FOR SELECT TO eshop_app USING ((status = ANY (ARRAY['pending'::text, 'processing'::text])));


--
-- Name: orders orders_update_pending_processing; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY orders_update_pending_processing ON public.orders FOR UPDATE TO eshop_app USING (true) WITH CHECK (true);


--
-- Name: TABLE orders; Type: ACL; Schema: public; Owner: postgres
--

GRANT SELECT ON TABLE public.orders TO eshop_readonly;
GRANT SELECT,INSERT,UPDATE ON TABLE public.orders TO eshop_app;
GRANT SELECT ON TABLE public.orders TO eshop_report;
GRANT SELECT,INSERT,UPDATE ON TABLE public.orders TO eshop_manager;


--
-- Name: SEQUENCE orders_id_seq; Type: ACL; Schema: public; Owner: postgres
--

GRANT USAGE ON SEQUENCE public.orders_id_seq TO eshop_app;
GRANT USAGE ON SEQUENCE public.orders_id_seq TO eshop_manager;


--
-- PostgreSQL database dump complete
--

\unrestrict v1097MKLSLP3iKNQXMvVPKkE73kNkiB9C2NHMIABY4s8jXt1w6tABal5u8BCclL

