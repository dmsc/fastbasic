/*
 * mkfbh - convert the FastBasic markdown manual into an FBH3 help file.
 */
#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fbh_format.h"
#include "zx02.h"

/* Internal inline style hints retained by the parser; not serialized. */
enum {
    FBH_STYLE_STRONG = 0x01,
    FBH_STYLE_ITALIC = 0x02,
    FBH_STYLE_CODE = 0x04,
};

/* Target width for pre-rendered code/table lines; normal prose lines are
   stored as logical lines and wrapped by the viewer. */
#define DISPLAY_WIDTH 40

/* ------------------------------------------------------------------ */
/* Small utilities                                                     */
/* ------------------------------------------------------------------ */

static void *xmalloc(size_t n)
{
    void *p = malloc(n ? n : 1);
    if (!p) {
        fprintf(stderr, "mkfbh: out of memory\n");
        exit(1);
    }
    return p;
}

static void *xrealloc(void *p, size_t n)
{
    void *q = realloc(p, n ? n : 1);
    if (!q) {
        fprintf(stderr, "mkfbh: out of memory\n");
        exit(1);
    }
    return q;
}

static char *xstrdup(const char *s)
{
    size_t n = strlen(s);
    char *p = xmalloc(n + 1);
    memcpy(p, s, n + 1);
    return p;
}

static char *xstrndup(const char *s, size_t n)
{
    char *p = xmalloc(n + 1);
    memcpy(p, s, n);
    p[n] = '\0';
    return p;
}

typedef struct {
    char *data;
    size_t len, cap;
} Buf;

static void buf_init(Buf *b)
{
    b->data = NULL;
    b->len = b->cap = 0;
}

static void buf_free(Buf *b)
{
    free(b->data);
    b->data = NULL;
    b->len = b->cap = 0;
}

static void buf_reserve(Buf *b, size_t extra)
{
    if (b->len + extra + 1 > b->cap) {
        size_t cap = b->cap ? b->cap * 2 : 256;
        while (cap < b->len + extra + 1)
            cap *= 2;
        b->data = xrealloc(b->data, cap);
        b->cap = cap;
    }
}

static void buf_putc(Buf *b, int c)
{
    buf_reserve(b, 1);
    b->data[b->len++] = (char)c;
    b->data[b->len] = '\0';
}

static void buf_putn(Buf *b, const void *data, size_t n)
{
    buf_reserve(b, n);
    memcpy(b->data + b->len, data, n);
    b->len += n;
    b->data[b->len] = '\0';
}

static void buf_puts(Buf *b, const char *s)
{
    buf_putn(b, s, strlen(s));
}

/* ------------------------------------------------------------------ */
/* Pages and alias index                                               */
/* ------------------------------------------------------------------ */

typedef enum {
    PAGE_CHAPTER = 1,
    PAGE_SECTION = 2,
    PAGE_STATEMENT = 3,
    PAGE_FUNCTION = 4,
} PageKind;

#define ALIAS_PRIMARY 0x01

typedef struct {
    char *title;
    char *description; /* statement description, for duplicate title cleanup */
    char *func_name;   /* canonical function name, for merging duplicates */
    int parent;
    PageKind kind;
    int base_indent;   /* spaces removed from each line before rendering */
    Buf raw;           /* markdown-ish source body */
    Buf display;       /* rendered 40-column token stream */
    int chunk;
    int offset;
} Page;

typedef struct {
    Page *v;
    int n, cap;
} Pages;

static void pages_init(Pages *p)
{
    p->v = NULL;
    p->n = p->cap = 0;
}

static int pages_add(Pages *p, const char *title, int parent, PageKind kind, int base_indent)
{
    if (p->n == p->cap) {
        p->cap = p->cap ? p->cap * 2 : 128;
        p->v = xrealloc(p->v, (size_t)p->cap * sizeof(Page));
    }
    Page *pg = &p->v[p->n];
    memset(pg, 0, sizeof(*pg));
    pg->title = xstrdup(title);
    pg->description = NULL;
    pg->func_name = NULL;
    pg->parent = parent;
    pg->kind = kind;
    pg->base_indent = base_indent;
    buf_init(&pg->raw);
    buf_init(&pg->display);
    pg->chunk = -1;
    pg->offset = 0;
    return p->n++;
}

static void pages_free(Pages *p)
{
    for (int i = 0; i < p->n; i++) {
        free(p->v[i].title);
        free(p->v[i].description);
        free(p->v[i].func_name);
        buf_free(&p->v[i].raw);
        buf_free(&p->v[i].display);
    }
    free(p->v);
}

typedef struct {
    char *key;
    int page;
    uint8_t flags;
} Alias;

typedef struct {
    Alias *v;
    int n, cap;
} Aliases;

static void aliases_init(Aliases *a)
{
    a->v = NULL;
    a->n = a->cap = 0;
}

static void alias_add(Aliases *a, const char *key, int page, int primary)
{
    if (!key || !*key)
        return;
    /* Normalize key to uppercase. */
    size_t len = strlen(key);
    char *up = xmalloc(len + 1);
    for (size_t i = 0; i < len; i++)
        up[i] = (char)toupper((unsigned char)key[i]);
    up[len] = '\0';

    for (int i = 0; i < a->n; i++) {
        if (a->v[i].page == page && strcmp(a->v[i].key, up) == 0) {
            if (primary)
                a->v[i].flags |= ALIAS_PRIMARY;
            free(up);
            return;
        }
    }
    if (a->n == a->cap) {
        a->cap = a->cap ? a->cap * 2 : 256;
        a->v = xrealloc(a->v, (size_t)a->cap * sizeof(Alias));
    }
    a->v[a->n].key = up;
    a->v[a->n].page = page;
    a->v[a->n].flags = primary ? ALIAS_PRIMARY : 0;
    a->n++;
}

static void aliases_free(Aliases *a)
{
    for (int i = 0; i < a->n; i++)
        free(a->v[i].key);
    free(a->v);
}

static int alias_cmp(const void *pa, const void *pb)
{
    const Alias *a = pa, *b = pb;
    int c = strcmp(a->key, b->key);
    if (c)
        return c;
    if (a->page != b->page)
        return a->page < b->page ? -1 : 1;
    return 0;
}

static int ci_strcmp(const char *a, const char *b)
{
    while (*a && *b) {
        int ca = toupper((unsigned char)*a), cb = toupper((unsigned char)*b);
        if (ca != cb)
            return ca - cb;
        a++;
        b++;
    }
    return toupper((unsigned char)*a) - toupper((unsigned char)*b);
}

/* ------------------------------------------------------------------ */
/* Markdown helpers and manual parser                                  */
/* ------------------------------------------------------------------ */

static char *trim_dup(const char *s, size_t n)
{
    while (n > 0 && isspace((unsigned char)*s)) {
        s++;
        n--;
    }
    while (n > 0 && isspace((unsigned char)s[n - 1]))
        n--;
    return xstrndup(s, n);
}

static char *plain_text_dup(const char *s)
{
    Buf b;
    buf_init(&b);
    bool in_code = false;
    for (const char *p = s; *p; p++) {
        if (*p == '`') {
            in_code = !in_code;
            continue;
        }
        if (!in_code && *p == '*' && p[1] == '*') {
            p++;
            continue;
        }
        if (!in_code && (*p == '*' || *p == '_'))
            continue;
        buf_putc(&b, *p);
    }
    return b.data ? b.data : xstrdup("");
}

static bool is_underline(const char *s, char ch)
{
    if (!s[0] || s[0] != ch)
        return false;
    size_t n = 0;
    while (s[n] == ch)
        n++;
    while (s[n] && isspace((unsigned char)s[n]))
        n++;
    return n >= 3 && s[n] == '\0';
}

static int leading_spaces(const char *s)
{
    int n = 0;
    while (s[n] == ' ')
        n++;
    return n;
}

static bool is_function_section_title(const char *title)
{
    return strcmp(title, "Standard Functions") == 0 ||
           strcmp(title, "Atari Specific Functions") == 0 ||
           strcmp(title, "Floating Point Functions") == 0 ||
           strcmp(title, "String Functions") == 0 ||
           strcmp(title, "Low level Functions") == 0;
}

/* Append a word to a unique string list. */
typedef struct {
    char **v;
    int n, cap;
} StrList;

static void strlist_init(StrList *l)
{
    l->v = NULL;
    l->n = l->cap = 0;
}

static void strlist_add_unique(StrList *l, const char *s)
{
    if (!s || !*s)
        return;
    for (int i = 0; i < l->n; i++)
        if (strcmp(l->v[i], s) == 0)
            return;
    if (l->n == l->cap) {
        l->cap = l->cap ? l->cap * 2 : 8;
        l->v = xrealloc(l->v, (size_t)l->cap * sizeof(char *));
    }
    l->v[l->n++] = xstrdup(s);
}

static void strlist_free(StrList *l)
{
    for (int i = 0; i < l->n; i++)
        free(l->v[i]);
    free(l->v);
}

/* Extract statement canonical names/title and aliases from bold signatures. */
static char *statement_title_from_signatures(char **sig_lines, int nsig,
                                             StrList *canonical_out,
                                             StrList *aliases_out)
{
    strlist_init(canonical_out);
    strlist_init(aliases_out);
    char *title = NULL;

    for (int si = 0; si < nsig; si++) {
        const char *raw = sig_lines[si];
        size_t rlen = strlen(raw);
        while (rlen > 0 && isspace((unsigned char)raw[rlen - 1]))
            rlen--;
        size_t start = 0;
        if (rlen >= 2 && raw[0] == '*' && raw[1] == '*') {
            start = 2;
            if (rlen >= 4 && raw[rlen - 2] == '*' && raw[rlen - 1] == '*')
                rlen -= 2;
        }
        char *tmp_sig = xstrndup(raw + start, rlen - start);
        char *clean = plain_text_dup(tmp_sig);
        free(tmp_sig);
        /* Split at first '/' or " & " alias separator. */
        char *slash = strchr(clean, '/');
        char *amp = strstr(clean, " & ");
        char *sep = slash;
        const char *alias_start = slash ? slash + 1 : NULL;
        if (amp && (!sep || amp < sep)) {
            sep = amp;
            alias_start = amp + 3;
        }
        char *canon_part = sep ? xstrndup(clean, (size_t)(sep - clean)) : xstrdup(clean);

        /* First token. */
        char *p = canon_part;
        while (*p && isspace((unsigned char)*p))
            p++;
        char *tok_start = p;
        while (*p && !isspace((unsigned char)*p) && *p != '(')
            p++;
        char *tok = xstrndup(tok_start, (size_t)(p - tok_start));
        for (char *q = tok; *q; q++)
            *q = (char)toupper((unsigned char)*q);

        /* Special two-word "DLI SET". */
        if (strcmp(tok, "DLI") == 0) {
            char *q = p;
            while (*q && isspace((unsigned char)*q))
                q++;
            if (strncmp(q, "SET", 3) == 0 && (q[3] == '\0' || isspace((unsigned char)q[3])))
                tok = (free(tok), xstrdup("DLI SET"));
        }
        /* File-channel statements need "#" in their display/menu key. */
        if (strcmp(tok, "GET") == 0 || strcmp(tok, "PUT") == 0 ||
            strcmp(tok, "PRINT") == 0 || strcmp(tok, "INPUT") == 0 ||
            strcmp(tok, "OPEN") == 0 || strcmp(tok, "CLOSE") == 0 ||
            strcmp(tok, "XIO") == 0) {
            char *q = p;
            while (*q && isspace((unsigned char)*q))
                q++;
            if (*q == '#') {
                char *n = xmalloc(strlen(tok) + 3);
                sprintf(n, "%s #", tok);
                free(tok);
                tok = n;
            }
        }
        strlist_add_unique(canonical_out, tok);
        free(tok);
        free(canon_part);

        /* Aliases after slash / ampersand separator. */
        if (alias_start) {
            const char *a = alias_start;
            while (*a) {
                /* Each '/' separates another alias group; whitespace/comma
                   separates tokens inside a group. */
                while (*a && (isspace((unsigned char)*a) || *a == '/' || *a == ','))
                    a++;
                if (!*a)
                    break;
                if (!(isalnum((unsigned char)*a) || *a == '?' || *a == '@' ||
                      *a == '.' || *a == '-' || *a == '&' || *a == '%' || *a == '$' ||
                      *a == '\'' || *a == '#')) {
                    a++;
                    continue;
                }
                const char *b = a;
                while (*b && !isspace((unsigned char)*b) && *b != '/' && *b != ',')
                    b++;
                char *at = xstrndup(a, (size_t)(b - a));
                for (char *q = at; *q; q++)
                    *q = (char)toupper((unsigned char)*q);
                if (*at)
                    strlist_add_unique(aliases_out, at);
                free(at);
                a = b;
            }
        }
        free(clean);
    }

    if (canonical_out->n == 0) {
        title = xstrdup("?");
    } else {
        Buf b;
        buf_init(&b);
        for (int i = 0; i < canonical_out->n; i++) {
            if (i)
                buf_puts(&b, " / ");
            buf_puts(&b, canonical_out->v[i]);
        }
        title = b.data;
    }
    return title;
}

/* Extract function canonical name and optional abbreviation from a bullet. */
static void function_name_and_alias(const char *syntax, char **name_out, char **alias_out)
{
    *name_out = NULL;
    *alias_out = NULL;
    /* Canonical name: leading characters before whitespace, '(', or '/'. */
    const char *p = syntax;
    while (*p && isspace((unsigned char)*p))
        p++;
    const char *s = p;
    while (*p && !isspace((unsigned char)*p) && *p != '(' && *p != '/')
        p++;
    if (p > s) {
        char *n = xstrndup(s, (size_t)(p - s));
        for (char *q = n; *q; q++)
            *q = (char)toupper((unsigned char)*q);
        *name_out = n;
    }
    /* Abbreviation after '/'.  Stop before parameters or markdown '_'. */
    const char *slash = strchr(syntax, '/');
    if (slash) {
        const char *a = slash + 1;
        while (*a && isspace((unsigned char)*a))
            a++;
        const char *b = a;
        while (*b && !isspace((unsigned char)*b) && *b != '(' && *b != '_' && *b != ':')
            b++;
        if (b > a) {
            char *al = xstrndup(a, (size_t)(b - a));
            for (char *q = al; *q; q++)
                *q = (char)toupper((unsigned char)*q);
            *alias_out = al;
        }
    }
}

static int find_function_page(Pages *pages, const char *name, int parent)
{
    for (int i = 0; i < pages->n; i++) {
        Page *pg = &pages->v[i];
        if (pg->kind == PAGE_FUNCTION && pg->parent == parent && pg->func_name &&
            strcmp(pg->func_name, name) == 0)
            return i;
    }
    return -1;
}

static char **split_file_lines(char *text, int *count_out)
{
    int cap = 1024, n = 0;
    char **lines = xmalloc((size_t)cap * sizeof(char *));
    char *p = text;
    while (*p) {
        if (n == cap) {
            cap *= 2;
            lines = xrealloc(lines, (size_t)cap * sizeof(char *));
        }
        lines[n++] = p;
        char *nl = strchr(p, '\n');
        if (!nl)
            break;
        *nl = '\0';
        size_t l = strlen(p);
        if (l > 0 && p[l - 1] == '\r')
            p[l - 1] = '\0';
        p = nl + 1;
    }
    *count_out = n;
    return lines;
}

static char *read_whole_file(const char *path, size_t *len_out)
{
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "mkfbh: cannot open '%s': %s\n", path, strerror(errno));
        exit(1);
    }
    if (fseek(f, 0, SEEK_END) != 0) {
        fprintf(stderr, "mkfbh: cannot seek '%s'\n", path);
        exit(1);
    }
    long sz = ftell(f);
    if (sz < 0) {
        fprintf(stderr, "mkfbh: cannot size '%s'\n", path);
        exit(1);
    }
    rewind(f);
    char *data = xmalloc((size_t)sz + 1);
    size_t rd = fread(data, 1, (size_t)sz, f);
    fclose(f);
    data[rd] = '\0';
    if (len_out)
        *len_out = rd;
    return data;
}

/* Parse manual.md into page objects and aliases. */
static void parse_manual(const char *path, const char *version, Pages *pages, Aliases *aliases)
{
    size_t file_len = 0;
    char *raw = read_whole_file(path, &file_len);
    (void)file_len;
    char *text_copy = xstrdup(raw);
    int nlines = 0;
    char **lines = split_file_lines(text_copy, &nlines);

    /* Replace %VERSION% in content lines while parsing below. */
    int cur_chapter = -1, cur_section = -1, cur_page = -1;
    int functions_page = -1;
    bool in_statements_chapter = false;
    bool in_function_section = false;

    for (int i = 0; i < nlines; i++) {
        char *line = lines[i];
        /* Setext heading: current line followed by all '=' or all '-'. */
        if (i + 1 < nlines && line[0] && !isspace((unsigned char)line[0]) &&
            (is_underline(lines[i + 1], '=') || is_underline(lines[i + 1], '-'))) {
            char level_ch = lines[i + 1][0];
            char *title = trim_dup(line, strlen(line));
            int parent;
            PageKind kind;
            int base = 0;
            int new_page;
            if (level_ch == '=') {
                parent = -1;
                kind = PAGE_CHAPTER;
                new_page = pages_add(pages, title, parent, kind, base);
                cur_chapter = new_page;
                cur_section = -1;
                in_statements_chapter = strcmp(title, "List Of Statements") == 0;
                if (strcmp(title, "Functions") == 0)
                    functions_page = new_page;
                in_function_section = false;
            } else {
                kind = PAGE_SECTION;
                parent = cur_chapter;
                if (functions_page >= 0 && is_function_section_title(title))
                    parent = functions_page;
                new_page = pages_add(pages, title, parent, kind, base);
                cur_section = new_page;
                if (strcmp(title, "Functions") == 0)
                    functions_page = new_page;
                in_function_section = is_function_section_title(title);
            }
            cur_page = new_page;
            free(title);
            i++; /* skip underline */
            continue;
        }

        if (cur_page < 0) {
            /* Skip leading document title/metadata before first heading. */
            continue;
        }
        Page *cp = &pages->v[cur_page];

        /* Statement entries: contiguous bold lines, at least 2 lines. */
        if (in_statements_chapter && line[0] == '*' && line[1] == '*') {
            int j = i;
            while (j < nlines && lines[j][0] == '*' && lines[j][1] == '*')
                j++;
            int nruns = j - i;
            if (nruns >= 2) {
                char *title = NULL;
                StrList canon, al;
                char **sigs = xmalloc((size_t)(nruns - 1) * sizeof(char *));
                for (int k = 1; k < nruns; k++)
                    sigs[k - 1] = lines[i + k];
                title = statement_title_from_signatures(sigs, nruns - 1, &canon, &al);
                free(sigs);
                int parent = cur_section >= 0 ? cur_section : cur_chapter;
                int pid = pages_add(pages, title, parent, PAGE_STATEMENT, 2);
                Page *pg = &pages->v[pid];
                char *tmp_desc = trim_dup(lines[i], strlen(lines[i]));
                pg->description = plain_text_dup(tmp_desc);
                free(tmp_desc);
                for (int k = 0; k < nruns; k++) {
                    buf_puts(&pg->raw, lines[i + k]);
                    buf_putc(&pg->raw, '\n');
                }
                for (int k = 0; k < canon.n; k++)
                    alias_add(aliases, canon.v[k], pid, k == 0);
                for (int k = 0; k < al.n; k++)
                    alias_add(aliases, al.v[k], pid, 0);
                free(title);
                strlist_free(&canon);
                strlist_free(&al);
                cur_page = pid;
                i = j - 1;
                continue;
            } else {
                /* Single bold line: a subsection heading like "DLI Examples". */
                char *t = plain_text_dup(line);
                char *title = trim_dup(t, strlen(t));
                free(t); /* title is a separate copy */
                int parent = cur_section >= 0 ? cur_section : cur_chapter;
                int pid = pages_add(pages, title, parent, PAGE_SECTION, 2);
                free(title);
                cur_page = pid;
                continue;
            }
        }

        /* Function bullet entries at column 0 inside function sections. */
        if (in_function_section && line[0] == '-' && line[1] == ' ') {
            const char *s = line + 2;
            /* Split syntax and description at the first ':'. */
            const char *colon = strchr(s, ':');
            char *syntax, *desc;
            if (colon) {
                syntax = trim_dup(s, (size_t)(colon - s));
                desc = trim_dup(colon + 1, strlen(colon + 1));
            } else {
                syntax = trim_dup(s, strlen(s));
                desc = NULL;
            }
            char *name = NULL, *alias = NULL;
            function_name_and_alias(syntax, &name, &alias);
            if (!name)
                name = xstrdup("?");
            int parent = cur_section >= 0 ? cur_section : cur_chapter;
            int pid = find_function_page(pages, name, parent);
            if (pid < 0) {
                pid = pages_add(pages, name, parent, PAGE_FUNCTION, 2);
                Page *pg = &pages->v[pid];
                pg->func_name = xstrdup(name);
                buf_putc(&pg->raw, '\x01');
                buf_puts(&pg->raw, syntax);
                buf_putc(&pg->raw, '\n');
                if (desc && *desc) {
                    buf_puts(&pg->raw, "  ");
                    buf_puts(&pg->raw, desc);
                    buf_putc(&pg->raw, '\n');
                }
                alias_add(aliases, name, pid, 1);
            } else {
                Page *pg = &pages->v[pid];
                buf_putc(&pg->raw, '\n');
                buf_putc(&pg->raw, '\x01');
                buf_puts(&pg->raw, syntax);
                buf_putc(&pg->raw, '\n');
                if (desc && *desc) {
                    buf_puts(&pg->raw, "  ");
                    buf_puts(&pg->raw, desc);
                    buf_putc(&pg->raw, '\n');
                }
            }
            if (alias)
                alias_add(aliases, alias, pid, 0);
            free(name);
            free(alias);
            free(syntax);
            free(desc);
            cur_page = pid;
            continue;
        }

        /* Regular content appended to current page, with %VERSION% replacement. */
        cp = &pages->v[cur_page];
        if (strstr(line, "%VERSION%")) {
            const char *p = line;
            const char *hit;
            while ((hit = strstr(p, "%VERSION%")) != NULL) {
                buf_putn(&cp->raw, p, (size_t)(hit - p));
                buf_puts(&cp->raw, version);
                p = hit + strlen("%VERSION%");
            }
            buf_puts(&cp->raw, p);
        } else {
            buf_puts(&cp->raw, line);
        }
        buf_putc(&cp->raw, '\n');
    }

    /* Disambiguate duplicate statement titles with descriptions. */
    char **new_titles = calloc((size_t)pages->n, sizeof(char *));
    for (int i = 0; i < pages->n; i++) {
        Page *a = &pages->v[i];
        if (a->kind != PAGE_STATEMENT)
            continue;
        int dup = 0;
        for (int j = 0; j < pages->n; j++) {
            if (i == j)
                continue;
            Page *b = &pages->v[j];
            if (b->kind == PAGE_STATEMENT && strcmp(a->title, b->title) == 0)
                dup = 1;
        }
        if (dup && a->description && *a->description) {
            char *nt = xmalloc(strlen(a->title) + strlen(a->description) + 4);
            sprintf(nt, "%s - %s", a->title, a->description);
            new_titles[i] = nt;
        }
    }
    for (int i = 0; i < pages->n; i++) {
        if (new_titles[i]) {
            free(pages->v[i].title);
            pages->v[i].title = new_titles[i];
        }
    }
    free(new_titles);

    free(lines);
    free(text_copy);
    free(raw);
}

/* Reserve pages 0 (Contents) and 1 (Keywords) before the parsed manual
   pages, shifting all page references by 2. */
static void insert_generated_pages(Pages *pages, Aliases *aliases)
{
    int old_n = pages->n;
    if (old_n + 2 > pages->cap) {
        pages->cap = pages->cap ? pages->cap * 2 : 128;
        while (pages->cap < old_n + 2)
            pages->cap *= 2;
        pages->v = xrealloc(pages->v, (size_t)pages->cap * sizeof(Page));
    }
    memmove(&pages->v[2], &pages->v[0], (size_t)old_n * sizeof(Page));
    pages->n = old_n + 2;
    for (int i = 0; i < 2; i++) {
        Page *pg = &pages->v[i];
        memset(pg, 0, sizeof(*pg));
        pg->title = xstrdup(i == 0 ? "Contents" : "Keywords");
        pg->parent = -1;
        pg->kind = PAGE_CHAPTER;
        buf_init(&pg->raw);
        buf_init(&pg->display);
        pg->chunk = -1;
    }
    for (int i = 2; i < pages->n; i++)
        if (pages->v[i].parent >= 0)
            pages->v[i].parent += 2;
    for (int i = 0; i < aliases->n; i++)
        if (aliases->v[i].page >= 0)
            aliases->v[i].page += 2;
}

/* ------------------------------------------------------------------ */
/* Display-stream renderer                                             */
/* ------------------------------------------------------------------ */

typedef struct {
    unsigned char ch;
    uint8_t style;
    int link; /* -1 = none, else page index */
} Glyph;

typedef struct {
    Glyph *v;
    int n, cap;
} GlyphBuf;

static void gb_init(GlyphBuf *g)
{
    g->v = NULL;
    g->n = g->cap = 0;
}

static void gb_clear(GlyphBuf *g)
{
    g->n = 0;
}

static void gb_add(GlyphBuf *g, unsigned char ch, uint8_t style, int link)
{
    if (g->n == g->cap) {
        g->cap = g->cap ? g->cap * 2 : 128;
        g->v = xrealloc(g->v, (size_t)g->cap * sizeof(Glyph));
    }
    g->v[g->n].ch = ch;
    g->v[g->n].style = style;
    g->v[g->n].link = link;
    g->n++;
}

static void gb_free(GlyphBuf *g)
{
    free(g->v);
}

typedef struct {
    Buf *out;
    int emitted_lines;
} DisplayWriter;

static void dw_init(DisplayWriter *w, Buf *out)
{
    memset(w, 0, sizeof(*w));
    w->out = out;
}

static void dw_emit_empty(DisplayWriter *w)
{
    buf_putc(w->out, FBH_CHAR_EOL);
    w->emitted_lines++;
}

/* Emit one display visual line.  Links are closed at EOL implicitly. */
static void dw_emit_visual_line(DisplayWriter *w, const Glyph *g, int n,
                                uint8_t line_class)
{
    if (n <= 0) {
        dw_emit_empty(w);
        return;
    }
    Buf *out = w->out;
    int cur_link = -1;
    for (int i = 0; i < n; i++) {
        Glyph gl = g[i];
        if (gl.link != cur_link) {
            if (cur_link >= 0)
                buf_putc(out, FBH_CHAR_LINK_END);
            if (gl.link >= 0) {
                buf_putc(out, FBH_CHAR_LINK_START);
                buf_putc(out, (uint8_t)gl.link);
            }
            cur_link = gl.link;
        }
        if (gl.ch == FBH_CHAR_EOL)
            buf_putc(out, ' ');
        else
            buf_putc(out, gl.ch);
    }
    buf_putc(out, (uint8_t)(FBH_CHAR_EOL + line_class));
    w->emitted_lines++;
}

/* Wrap one logical prose/index line to 40 columns, matching the host
   viewer's word-wrap rules, and emit each visual line separately. */
static void dw_emit_wrapped(DisplayWriter *w, const Glyph *g, int n,
                            uint8_t indent, uint8_t line_class)
{
    if (n <= 0) {
        dw_emit_empty(w);
        return;
    }
    if (indent >= DISPLAY_WIDTH)
        indent = DISPLAY_WIDTH - 1;
    GlyphBuf lb;
    gb_init(&lb);
    int emitted = 0;
    int i = 0;
    int pending_start = 0, pending_n = 0;
    while (i < n) {
        if (g[i].ch == ' ') {
            if (pending_n == 0)
                pending_start = i;
            pending_n++;
            i++;
            continue;
        }
        int ws = i;
        while (i < n && g[i].ch != ' ')
            i++;
        int wl = i - ws;
        if (lb.n > 0 && lb.n + pending_n + wl > DISPLAY_WIDTH) {
            dw_emit_visual_line(w, lb.v, lb.n, line_class);
            lb.n = 0;
            emitted = 1;
            pending_n = 0;
            for (int k = 0; k < indent; k++)
                gb_add(&lb, ' ', 0, -1);
        }
        for (int k = 0; k < pending_n; k++) {
            if (lb.n >= DISPLAY_WIDTH) {
                dw_emit_visual_line(w, lb.v, lb.n, line_class);
                lb.n = 0;
                emitted = 1;
                for (int j = 0; j < indent; j++)
                    gb_add(&lb, ' ', 0, -1);
            }
            gb_add(&lb, g[pending_start + k].ch, g[pending_start + k].style,
                   g[pending_start + k].link);
        }
        pending_n = 0;
        while (wl > 0) {
            int avail = DISPLAY_WIDTH - lb.n;
            if (avail <= 0) {
                dw_emit_visual_line(w, lb.v, lb.n, line_class);
                lb.n = 0;
                emitted = 1;
                for (int j = 0; j < indent; j++)
                    gb_add(&lb, ' ', 0, -1);
                avail = DISPLAY_WIDTH - lb.n;
                if (avail <= 0)
                    avail = 1;
            }
            int take = wl < avail ? wl : avail;
            for (int k = 0; k < take; k++)
                gb_add(&lb, g[ws + k].ch, g[ws + k].style, g[ws + k].link);
            ws += take;
            wl -= take;
            if (wl > 0) {
                dw_emit_visual_line(w, lb.v, lb.n, line_class);
                lb.n = 0;
                emitted = 1;
                for (int j = 0; j < indent; j++)
                    gb_add(&lb, ' ', 0, -1);
            }
        }
    }
    if (lb.n > 0 || !emitted)
        dw_emit_visual_line(w, lb.v, lb.n, line_class);
    gb_free(&lb);
}

static void dw_emit_line(DisplayWriter *w, const Glyph *g, int n, uint8_t indent,
                         uint8_t line_class)
{
    dw_emit_wrapped(w, g, n, indent, line_class);
}

/* Emit glyphs as short no-wrap logical lines, breaking at spaces and
   indenting continuation lines by continuation columns. */
static void dw_emit_nowrap_wrapped(DisplayWriter *w, const Glyph *g, int n,
                                   int continuation, uint8_t indent_style,
                                   uint8_t line_class)
{
    if (n <= 0) {
        dw_emit_empty(w);
        return;
    }
    GlyphBuf lb;
    gb_init(&lb);
    int pos = 0;
    int cont = 0;
    while (pos < n) {
        int width = DISPLAY_WIDTH - cont;
        int rem = n - pos;
        int take = rem <= width ? rem : width;
        if (rem > width) {
            int brk = -1;
            for (int k = width; k > 0; k--) {
                if (g[pos + k - 1].ch == ' ') {
                    brk = k - 1;
                    break;
                }
            }
            if (brk > 0)
                take = brk;
        }
        gb_clear(&lb);
        for (int k = 0; k < cont; k++)
            gb_add(&lb, ' ', indent_style, -1);
        for (int k = 0; k < take; k++)
            gb_add(&lb, g[pos + k].ch, g[pos + k].style, g[pos + k].link);
        dw_emit_line(w, lb.v, lb.n, 0, line_class);
        pos += take;
        if (pos < n) {
            while (pos < n && g[pos].ch == ' ')
                pos++;
            if (pos < n)
                cont = continuation;
        }
    }
    gb_free(&lb);
}

/* Emit preformatted code glyphs as short no-wrap logical lines. */
static void dw_emit_code(DisplayWriter *w, const Glyph *g, int n)
{
    dw_emit_nowrap_wrapped(w, g, n, 4, FBH_STYLE_CODE, FBH_LINE_CODE);
}

static int alias_lookup_exact(const Aliases *aliases, const char *key, int cur_page)
{
    for (int i = 0; i < aliases->n; i++) {
        if (aliases->v[i].page == cur_page)
            continue;
        if (ci_strcmp(aliases->v[i].key, key) == 0)
            return aliases->v[i].page;
    }
    return -1;
}

static int lookup_code_link(const Aliases *aliases, const char *content, size_t len, int cur_page)
{
    char *s = trim_dup(content, len);
    if (!*s) {
        free(s);
        return -1;
    }
    int hit = alias_lookup_exact(aliases, s, cur_page);
    if (hit < 0) {
        /* Try the leading keyword token (e.g. RAND(3), PEEK(53279)). */
        char *p = s;
        char *st = p;
        while (*p && (isalnum((unsigned char)*p) || *p == '%' || *p == '$' ||
                      (*p == '-' && p == st)))
            p++;
        if (p > st) {
            char *tok = xstrndup(st, (size_t)(p - st));
            char *q = p;
            if (*q == '(' || isspace((unsigned char)*q) || *q == '#')
                hit = alias_lookup_exact(aliases, tok, cur_page);
            free(tok);
        }
    }
    free(s);
    return hit;
}

typedef struct {
    bool bold;
    bool italic_under;
    bool in_code_span;
} InlineState;

static bool has_later_star(const char *line, size_t from)
{
    for (size_t i = from; line[i]; i++) {
        if (line[i] == '*') {
            if (line[i + 1] == '*')
                continue;
            return true;
        }
    }
    return false;
}

static void parse_inline_line(const char *line, InlineState *st, const Aliases *aliases,
                              int cur_page, bool force_bold, GlyphBuf *gb)
{
    size_t n = strlen(line);
    bool star_italic = false;
    for (size_t i = 0; i < n; i++) {
        char c = line[i];
        uint8_t style = (force_bold || st->bold ? FBH_STYLE_STRONG : 0) |
                        (st->italic_under ? FBH_STYLE_ITALIC : 0) |
                        (st->in_code_span ? FBH_STYLE_CODE : 0);

        if (st->in_code_span) {
            if (c == '`') {
                st->in_code_span = false;
                continue;
            }
            gb_add(gb, (unsigned char)c, style, -1);
            continue;
        }
        if (c == '`') {
            /* Finding a matching backtick on the same line lets us turn the
               whole code span into a link if it names a statement/function. */
            size_t close = i + 1;
            while (close < n && line[close] != '`')
                close++;
            if (close < n) {
                int link = lookup_code_link(aliases, line + i + 1, close - i - 1, cur_page);
                uint8_t cs = style | FBH_STYLE_CODE;
                for (size_t k = i + 1; k < close; k++)
                    gb_add(gb, (unsigned char)line[k], cs, link);
                i = close;
            } else {
                st->in_code_span = true;
            }
            continue;
        }
        if (c == '*' && line[i + 1] == '*') {
            st->bold = !st->bold;
            i++;
            continue;
        }
        if (c == '*') {
            if (star_italic) {
                star_italic = false;
                continue;
            }
            if (line[i + 1] && !isspace((unsigned char)line[i + 1]) &&
                has_later_star(line, i + 1)) {
                star_italic = true;
                continue;
            }
            gb_add(gb, (unsigned char)c, style, -1);
            continue;
        }
        if (c == '_') {
            bool prev_alnum = i > 0 && isalnum((unsigned char)line[i - 1]);
            bool next_alnum = line[i + 1] && isalnum((unsigned char)line[i + 1]);
            if (st->italic_under) {
                if (!(prev_alnum && next_alnum)) {
                    st->italic_under = false;
                    continue;
                }
                gb_add(gb, (unsigned char)c, style, -1);
            } else {
                if (!prev_alnum && line[i + 1] && !isspace((unsigned char)line[i + 1])) {
                    st->italic_under = true;
                    continue;
                }
                gb_add(gb, (unsigned char)c, style, -1);
            }
            continue;
        }
        gb_add(gb, (unsigned char)c, style, -1);
    }
}

typedef struct {
    char *raw_text;
    int raw_lead;
    char *text;
    int lead;
    bool blank;
} SrcLine;

typedef struct {
    char **cells;
    int n;
} TableRow;

typedef struct {
    TableRow *rows;
    int n, cap;
} Table;

static void table_init(Table *t)
{
    t->rows = NULL;
    t->n = t->cap = 0;
}

static void table_free(Table *t)
{
    for (int i = 0; i < t->n; i++) {
        for (int j = 0; j < t->rows[i].n; j++)
            free(t->rows[i].cells[j]);
        free(t->rows[i].cells);
    }
    free(t->rows);
}

static void table_add_row(Table *t, char **cells, int n)
{
    if (t->n == t->cap) {
        t->cap = t->cap ? t->cap * 2 : 8;
        t->rows = xrealloc(t->rows, (size_t)t->cap * sizeof(TableRow));
    }
    t->rows[t->n].cells = cells;
    t->rows[t->n].n = n;
    t->n++;
}

static bool is_standalone_bold(const char *p)
{
    size_t n = strlen(p);
    return n >= 4 && p[0] == '*' && p[1] == '*' && p[n - 2] == '*' && p[n - 1] == '*';
}

/* Detect a bullet or numbered list marker; return the column where the item
   text starts (also the continuation indent). */
static bool parse_list_marker(const char *line, int *indent_out, int *content_col_out)
{
    int lead = 0;
    while (line[lead] == ' ')
        lead++;
    const char *p = line + lead;
    int marker = 0;
    if ((p[0] == '-' || p[0] == '*' || p[0] == '+') && p[1] == ' ') {
        marker = 2;
    } else if (isdigit((unsigned char)p[0])) {
        int d = 0;
        while (isdigit((unsigned char)p[d]))
            d++;
        if ((p[d] == '.' || p[d] == ')') && p[d + 1] == ' ')
            marker = d + 2;
    }
    if (!marker)
        return false;
    *indent_out = lead;
    *content_col_out = lead + marker;
    return true;
}

static void emit_logical_text(DisplayWriter *w, const char *text, const Aliases *aliases,
                              int page_id, bool force_bold, uint8_t indent)
{
    GlyphBuf gb;
    gb_init(&gb);
    InlineState st = {false, false, false};
    parse_inline_line(text, &st, aliases, page_id, force_bold, &gb);
    uint8_t line_class = FBH_LINE_NORMAL;
    bool any = false, all_strong = true;
    for (int i = 0; i < gb.n; i++) {
        if (gb.v[i].ch == ' ')
            continue;
        any = true;
        if (!(gb.v[i].style & FBH_STYLE_STRONG))
            all_strong = false;
    }
    if (any && all_strong)
        line_class = FBH_LINE_HEADING;
    dw_emit_line(w, gb.v, gb.n, indent, line_class);
    gb_free(&gb);
}

/* Parse and pre-render a contiguous markdown table block. */
static void render_table(DisplayWriter *w, SrcLine *src, int start, int end)
{
    Table table;
    table_init(&table);
    for (int i = start; i < end; i++) {
        const char *q = src[i].text;
        if (*q != '|')
            continue;
        char **cells = NULL;
        int ncells = 0, cap = 0;
        bool delimiter = true;
        const char *c = q + 1;
        while (*c) {
            const char *bar = strchr(c, '|');
            const char *stop = bar ? bar : c + strlen(c);
            char *raw = trim_dup(c, (size_t)(stop - c));
            bool cell_delim = true;
            for (char *x = raw; *x; x++) {
                if (*x != '-' && *x != ':' && !isspace((unsigned char)*x)) {
                    cell_delim = false;
                    break;
                }
            }
            if (!*raw || !cell_delim)
                delimiter = false;
            char *cell = plain_text_dup(raw);
            free(raw);
            if (ncells == cap) {
                cap = cap ? cap * 2 : 8;
                cells = xrealloc(cells, (size_t)cap * sizeof(char *));
            }
            cells[ncells++] = cell;
            if (!bar)
                break;
            c = bar + 1;
        }
        if (!delimiter && ncells > 0) {
            table_add_row(&table, cells, ncells);
        } else {
            for (int k = 0; k < ncells; k++)
                free(cells[k]);
            free(cells);
        }
    }
    if (table.n == 0) {
        table_free(&table);
        return;
    }
    int ncols = 0;
    for (int r = 0; r < table.n; r++)
        if (table.rows[r].n > ncols)
            ncols = table.rows[r].n;
    int *widths = calloc((size_t)ncols, sizeof(int));
    for (int r = 0; r < table.n; r++) {
        for (int c = 0; c < table.rows[r].n; c++) {
            int len = (int)strlen(table.rows[r].cells[c]);
            if (len > widths[c])
                widths[c] = len;
        }
    }
    int total = ncols > 0 ? ncols - 1 : 0;
    total *= 2;
    for (int c = 0; c < ncols; c++)
        total += widths[c];

    GlyphBuf lb;
    gb_init(&lb);
    if (total <= DISPLAY_WIDTH) {
        for (int r = 0; r < table.n; r++) {
            gb_clear(&lb);
            uint8_t style = (r == 0) ? FBH_STYLE_STRONG : 0;
            for (int c = 0; c < ncols; c++) {
                const char *cell = c < table.rows[r].n ? table.rows[r].cells[c] : "";
                int len = (int)strlen(cell);
                for (int k = 0; k < len; k++)
                    gb_add(&lb, (unsigned char)cell[k], style, -1);
                if (c + 1 < ncols) {
                    int pad = widths[c] - len + 2;
                    for (int k = 0; k < pad; k++)
                        gb_add(&lb, ' ', 0, -1);
                }
            }
            dw_emit_line(w, lb.v, lb.n, 0,
                         r == 0 ? FBH_LINE_HEADING : FBH_LINE_CODE);
        }
    } else {
        /* Wide table fallback: one row per line, wrapped into short
           pre-rendered no-wrap lines with a continuation indent. */
        for (int r = 0; r < table.n; r++) {
            Buf row;
            buf_init(&row);
            uint8_t style = (r == 0) ? FBH_STYLE_STRONG : 0;
            for (int c = 0; c < table.rows[r].n; c++) {
                if (c)
                    buf_puts(&row, " | ");
                buf_puts(&row, table.rows[r].cells[c]);
            }
            gb_clear(&lb);
            for (size_t k = 0; k < row.len; k++)
                gb_add(&lb, (unsigned char)row.data[k], style, -1);
            dw_emit_nowrap_wrapped(w, lb.v, lb.n, 2, 0,
                                   r == 0 ? FBH_LINE_HEADING : FBH_LINE_CODE);
            buf_free(&row);
        }
    }
    free(widths);
    gb_free(&lb);
    table_free(&table);
}

static SrcLine *normalize_page_lines(Page *pg, char *copy, int *count_out)
{
    int nlines = 0;
    char **lines = split_file_lines(copy, &nlines);
    SrcLine *src = xmalloc((size_t)(nlines ? nlines : 1) * sizeof(SrcLine));
    for (int i = 0; i < nlines; i++) {
        char *raw = lines[i];
        int raw_lead = leading_spaces(raw);
        char *p = raw;
        if (pg->base_indent > 0 && raw_lead >= pg->base_indent)
            p += pg->base_indent;
        size_t len = strlen(p);
        while (len > 0 && isspace((unsigned char)p[len - 1]))
            p[--len] = '\0';
        src[i].raw_text = raw;
        src[i].raw_lead = raw_lead;
        src[i].text = p;
        src[i].lead = leading_spaces(p);
        src[i].blank = (p[0] == '\0');
    }
    free(lines);
    *count_out = nlines;
    return src;
}

/* Render one page's raw markdown to logical display lines. */
static void render_page(Page *pg, int page_id, const Aliases *aliases)
{
    DisplayWriter w;
    dw_init(&w, &pg->display);

    char *copy = xstrndup(pg->raw.data ? pg->raw.data : "", pg->raw.len);
    int nlines = 0;
    SrcLine *src = normalize_page_lines(pg, copy, &nlines);
    bool prev_blank = true;
    bool last_emitted_blank = true;
    bool any_output = false;

    int i = 0;
    while (i < nlines) {
        if (src[i].blank) {
            prev_blank = true;
            if (any_output && !last_emitted_blank) {
                dw_emit_empty(&w);
                last_emitted_blank = true;
            }
            i++;
            continue;
        }
        char *p = src[i].text;

        /* Markdown table block. */
        if (p[0] == '|') {
            int j = i;
            while (j < nlines && !src[j].blank && src[j].text[0] == '|')
                j++;
            int before = w.emitted_lines;
            render_table(&w, src, i, j);
            if (w.emitted_lines > before) {
                any_output = true;
                last_emitted_blank = false;
            }
            prev_blank = false;
            i = j;
            continue;
        }

        /* Preformatted code block: indented >=4 in the source after a blank
           line.  Use the block's minimum indentation so examples with 4-space
           or 6-space source indentation both preserve relative indentation. */
        if (src[i].raw_lead >= 4 && prev_blank) {
            int j = i;
            int min_lead = src[i].raw_lead;
            while (j < nlines && !src[j].blank && src[j].raw_lead >= 4) {
                if (src[j].raw_lead < min_lead)
                    min_lead = src[j].raw_lead;
                j++;
            }
            for (int k = i; k < j; k++) {
                const char *code = src[k].raw_text + min_lead;
                GlyphBuf cg;
                gb_init(&cg);
                for (const char *q = code; *q; q++) {
                    if (*q == '`')
                        continue;
                    gb_add(&cg, (unsigned char)*q, FBH_STYLE_CODE, -1);
                }
                dw_emit_code(&w, cg.v, cg.n);
                gb_free(&cg);
                any_output = true;
                last_emitted_blank = false;
            }
            prev_blank = false;
            i = j;
            continue;
        }

        /* List item: join continuation lines into one logical paragraph. */
        int list_indent, content_col;
        if (parse_list_marker(p, &list_indent, &content_col)) {
            Buf item;
            buf_init(&item);
            buf_putn(&item, p, (size_t)content_col);
            const char *c = p + content_col;
            while (*c == ' ')
                c++;
            buf_puts(&item, c);
            int j = i + 1;
            while (j < nlines && !src[j].blank) {
                const char *q = src[j].text;
                int qi, qc;
                if (q[0] == '|' || q[0] == '\x01' || is_standalone_bold(q))
                    break;
                if (parse_list_marker(q, &qi, &qc))
                    break;
                if (src[j].lead < content_col)
                    break;
                const char *qs = q;
                while (*qs == ' ')
                    qs++;
                if (*qs) {
                    buf_putc(&item, ' ');
                    buf_puts(&item, qs);
                }
                j++;
            }
            emit_logical_text(&w, item.data ? item.data : "", aliases, page_id, false,
                              (uint8_t)content_col);
            buf_free(&item);
            any_output = true;
            last_emitted_blank = false;
            prev_blank = false;
            i = j;
            continue;
        }

        /* Synthetic function syntax line. */
        if (p[0] == '\x01') {
            emit_logical_text(&w, p + 1, aliases, page_id, true, 0);
            any_output = true;
            last_emitted_blank = false;
            prev_blank = false;
            i++;
            continue;
        }

        /* Standalone bold description/signature lines. */
        if (is_standalone_bold(p)) {
            emit_logical_text(&w, p, aliases, page_id, false, 0);
            any_output = true;
            last_emitted_blank = false;
            prev_blank = false;
            i++;
            continue;
        }

        /* Normal prose paragraph: join consecutive source lines into one
           logical long line; the viewer wraps it to the screen width. */
        Buf para;
        buf_init(&para);
        buf_puts(&para, p);
        int j = i + 1;
        while (j < nlines && !src[j].blank) {
            const char *q = src[j].text;
            int qi, qc;
            if (q[0] == '|' || q[0] == '\x01' || is_standalone_bold(q))
                break;
            if (parse_list_marker(q, &qi, &qc))
                break;
            if (src[j].lead >= 4)
                break;
            const char *qs = q;
            while (*qs == ' ')
                qs++;
            if (*qs) {
                buf_putc(&para, ' ');
                buf_puts(&para, qs);
            }
            j++;
        }
        emit_logical_text(&w, para.data ? para.data : "", aliases, page_id, false, 0);
        buf_free(&para);
        any_output = true;
        last_emitted_blank = false;
        prev_blank = false;
        i = j;
    }

    /* Drop trailing blank lines from the page. */
    while (pg->display.len >= 1 &&
           (unsigned char)pg->display.data[pg->display.len - 1] >= FBH_CHAR_EOL &&
           (unsigned char)pg->display.data[pg->display.len - 1] <= FBH_CHAR_EOL_CODE) {
        if (pg->display.len == 1 ||
            ((unsigned char)pg->display.data[pg->display.len - 2] >= FBH_CHAR_EOL &&
             (unsigned char)pg->display.data[pg->display.len - 2] <= FBH_CHAR_EOL_CODE)) {
            pg->display.len--;
            pg->display.data[pg->display.len] = '\0';
        } else {
            break;
        }
    }

    free(src);
    free(copy);
}

/* ------------------------------------------------------------------ */
/* Container writer and zx02 compression                               */
/* ------------------------------------------------------------------ */

/* Append a link to every direct child page below the page text.  Child
   pages are listed one per line in document order. */
static void append_section_links(Pages *pages)
{
    for (int i = 0; i < pages->n; i++) {
        Page *parent = &pages->v[i];
        int nlinks = 0;
        for (int j = 0; j < pages->n; j++) {
            Page *child = &pages->v[j];
            if (child->parent == i)
                nlinks++;
        }
        if (!nlinks)
            continue;
        DisplayWriter w;
        dw_init(&w, &parent->display);
        if (parent->display.len > 0)
            dw_emit_empty(&w);
        for (int j = 0; j < pages->n; j++) {
            Page *child = &pages->v[j];
            if (child->parent != i)
                continue;
            GlyphBuf gb;
            gb_init(&gb);
            for (const char *p = child->title; *p; p++)
                gb_add(&gb, (unsigned char)*p, 0, j);
            dw_emit_line(&w, gb.v, gb.n, 0, FBH_LINE_NORMAL);
            gb_free(&gb);
        }
    }
}

/* Return the nesting depth of a manual page in the parent hierarchy. */
static int page_tree_depth(const Pages *pages, int page)
{
    int depth = 0;
    int cur = pages->v[page].parent;
    while (cur >= 0 && cur < pages->n && depth < 8) {
        depth++;
        cur = pages->v[cur].parent;
    }
    return depth;
}

/* Build page 0: flattened TOC with links to every manual page. */
static void generate_contents_page(Pages *pages)
{
    DisplayWriter w;
    dw_init(&w, &pages->v[0].display);
    for (int i = 2; i < pages->n; i++) {
        Page *pg = &pages->v[i];
        int depth = page_tree_depth(pages, i);
        int indent = depth > 5 ? 5 : depth;
        GlyphBuf gb;
        gb_init(&gb);
        for (int k = 0; k < indent; k++) {
            gb_add(&gb, ' ', 0, -1);
            gb_add(&gb, ' ', 0, -1);
        }
        if (depth > 0) {
            gb_add(&gb, '-', 0, -1);
            gb_add(&gb, ' ', 0, -1);
        }
        for (const char *p = pg->title; *p; p++)
            gb_add(&gb, (unsigned char)*p, 0, i);
        dw_emit_line(&w, gb.v, gb.n, 0, FBH_LINE_NORMAL);
        gb_free(&gb);
    }
}

typedef struct {
    const char *key;
    int page;
} Keyword;

static const char *keyword_group_key(const char *s)
{
    while (*s && !isalnum((unsigned char)*s))
        s++;
    return s;
}

static int keyword_cmp(const void *pa, const void *pb)
{
    const Keyword *a = pa, *b = pb;
    const char *ag = keyword_group_key(a->key);
    const char *bg = keyword_group_key(b->key);
    int c = ci_strcmp(ag, bg);
    if (c)
        return c;
    bool a_symbol = ag != a->key;
    bool b_symbol = bg != b->key;
    if (a_symbol != b_symbol)
        return a_symbol ? 1 : -1;
    c = ci_strcmp(a->key, b->key);
    if (c)
        return c;
    if (a->page != b->page)
        return a->page < b->page ? -1 : 1;
    return 0;
}

/* Build page 1: merged primary statement/function keywords in a compact
   multi-column grid (four columns when they fit in 40 columns). */
static void generate_keywords_page(Pages *pages, Aliases *aliases)
{
    Keyword *kw = xmalloc((size_t)(aliases->n ? aliases->n : 1) * sizeof(Keyword));
    int n = 0;
    for (int i = 0; i < aliases->n; i++) {
        Alias *a = &aliases->v[i];
        if (!(a->flags & ALIAS_PRIMARY))
            continue;
        if (a->page < 0 || a->page >= pages->n)
            continue;
        PageKind kind = pages->v[a->page].kind;
        if (kind != PAGE_STATEMENT && kind != PAGE_FUNCTION)
            continue;
        kw[n].key = a->key;
        kw[n].page = a->page;
        n++;
    }
    qsort(kw, (size_t)n, sizeof(Keyword), keyword_cmp);

    DisplayWriter w;
    dw_init(&w, &pages->v[1].display);
    if (n > 0) {
        int widths[4] = {0, 0, 0, 0};
        int cols, sum;
        for (cols = 4; cols > 1; cols--) {
            sum = 0;
            for (int c = 0; c < cols; c++) {
                int m = 0;
                for (int i = c; i < n; i += cols) {
                    int len = (int)strlen(kw[i].key);
                    if (len > m)
                        m = len;
                }
                widths[c] = m;
                sum += m;
            }
            if (sum + (cols - 1) <= DISPLAY_WIDTH)
                break;
        }
        if (cols == 1) {
            widths[0] = 0;
            for (int i = 0; i < n; i++) {
                int len = (int)strlen(kw[i].key);
                if (len > widths[0])
                    widths[0] = len;
            }
            sum = widths[0];
        }
        int gap = cols > 1 ? (DISPLAY_WIDTH - sum) / (cols - 1) : 0;
        int starts[4] = {0, 0, 0, 0};
        int start = 0;
        for (int c = 0; c < cols; c++) {
            starts[c] = start;
            start += widths[c] + gap;
        }
        int rows = (n + cols - 1) / cols;
        GlyphBuf row;
        gb_init(&row);
        for (int r = 0; r < rows; r++) {
            gb_clear(&row);
            for (int c = 0; c < cols; c++) {
                int idx = r * cols + c;
                if (idx >= n)
                    break;
                while (row.n < starts[c])
                    gb_add(&row, ' ', 0, -1);
                for (const char *p = kw[idx].key; *p; p++)
                    gb_add(&row, (unsigned char)*p, 0, kw[idx].page);
            }
            dw_emit_line(&w, row.v, row.n, 0, FBH_LINE_NORMAL);
        }
        gb_free(&row);
    }
    free(kw);
}

/* Compute string pool offsets by walking pages and aliases, then write all
   index sections into a buffer before chunk table.  Page titles and alias
   keys share one canonical pool: equal text always has the same offset. */
typedef struct {
    uint16_t *page_title_off;
    uint16_t *alias_key_off;
    Buf strings;
} StringPool;

static uint16_t string_pool_intern(StringPool *sp, const char *s)
{
    size_t off = 1;
    while (off < sp->strings.len) {
        const char *p = sp->strings.data + off;
        if (strcmp(p, s) == 0)
            return (uint16_t)off;
        off += strlen(p) + 1;
    }
    uint16_t new_off = (uint16_t)sp->strings.len;
    buf_puts(&sp->strings, s);
    buf_putc(&sp->strings, '\0');
    return new_off;
}

static void build_strings(Pages *pages, Aliases *aliases, StringPool *sp)
{
    sp->strings.data = NULL;
    sp->strings.len = sp->strings.cap = 0;
    /* Offset 0 is reserved so a zero offset can mean "not found". */
    buf_putc(&sp->strings, '\0');
    sp->page_title_off = xmalloc((size_t)pages->n * sizeof(uint16_t));
    sp->alias_key_off = xmalloc((size_t)aliases->n * sizeof(uint16_t));
    for (int i = 0; i < pages->n; i++)
        sp->page_title_off[i] = string_pool_intern(sp, pages->v[i].title);
    for (int i = 0; i < aliases->n; i++)
        sp->alias_key_off[i] = string_pool_intern(sp, aliases->v[i].key);
}

static void free_strings(StringPool *sp)
{
    free(sp->page_title_off);
    free(sp->alias_key_off);
    buf_free(&sp->strings);
}

/* Pack whole pages into the first chunk with room up to target bytes.
   A page larger than target (but within FBH_MAX_CHUNK_RAW) is placed alone
   in its own chunk with a warning. */
static int group_chunks(Pages *pages, int target, int *max_raw_out)
{
    int *raw = xmalloc((size_t)pages->n * sizeof(int));
    int chunk_count = 0;
    int max_raw = 0;
    for (int i = 0; i < pages->n; i++) {
        Page *pg = &pages->v[i];
        int body_len = (int)pg->display.len;
        if (body_len == 0) {
            pg->chunk = -1;
            continue;
        }
        int len = body_len + 1; /* include the NUL stream terminator */
        if (len > FBH_MAX_CHUNK_RAW) {
            fprintf(stderr,
                    "mkfbh: page %d '%s' display is %d bytes (%d with "
                    "terminator, maximum %d)\n",
                    i, pg->title, body_len, len, FBH_MAX_CHUNK_RAW);
            free(raw);
            return -1;
        }
        if (len > target) {
            fprintf(stderr,
                    "mkfbh: warning: page %d '%s' is %d bytes (%d with "
                    "terminator), larger than chunk target %d; placing it in "
                    "its own chunk\n",
                    i, pg->title, body_len, len, target);
            pg->chunk = chunk_count;
            pg->offset = 0;
            raw[chunk_count++] = len;
            if (len > max_raw)
                max_raw = len;
            continue;
        }
        int c;
        for (c = 0; c < chunk_count; c++) {
            if (raw[c] + len <= target)
                break;
        }
        if (c == chunk_count)
            raw[chunk_count++] = 0;
        pg->chunk = c;
        pg->offset = raw[c];
        raw[c] += len;
        if (raw[c] > max_raw)
            max_raw = raw[c];
    }
    free(raw);
    *max_raw_out = max_raw;
    return chunk_count;
}

static bool write_all(FILE *f, const void *data, size_t len)
{
    return len == 0 || fwrite(data, 1, len, f) == len;
}

#define ZX02_MAX_OFFSET 32640

/* Compress data with an optional prefix dictionary using the vendored zx02
   library.  Returns a malloc'd compressed buffer, or NULL on failure. */
static uint8_t *compress_buffer(const void *prefix, size_t prefix_len,
                                const void *data, size_t len, size_t *out_len)
{
    if (len == 0 || len > (size_t)INT_MAX || prefix_len > (size_t)INT_MAX ||
        prefix_len > (size_t)INT_MAX - len) {
        fprintf(stderr, "mkfbh: input too large for zx02 compressor\n");
        return NULL;
    }
    size_t input_len = prefix_len + len;
    unsigned char *input = malloc(input_len);
    if (!input) {
        fprintf(stderr, "mkfbh: out of memory\n");
        return NULL;
    }
    if (prefix_len)
        memcpy(input, prefix, prefix_len);
    memcpy(input + prefix_len, data, len);

    zx02_state s;
    memset(&s, 0, sizeof(s));
    s.input_data = input;
    s.input_size = (int)input_len;
    s.skip = (int)prefix_len;
    s.initial_offset = 1;
    s.offset_limit = ZX02_MAX_OFFSET;
    s.quiet = 1;

    optimize(&s);
    int output_size = 0;
    int delta = 0;
    unsigned char *output = compress(&s, &output_size, &delta);
    free(input);
    if (!output || output_size < 0) {
        free(output);
        return NULL;
    }
    *out_len = (size_t)output_size;
    return output;
}

static void usage(const char *prog)
{
    fprintf(stderr,
            "Usage: %s [options] input.md output.fbh\n"
            "  --chunk-size N    target raw chunk size (default: 4096; a\n"
            "                    larger single page is placed alone with a warning)\n"
            "  --version STR     replacement for %%VERSION%% (default: 5.0-beta)\n"
            "  --no-prefix       do not use the index as zx02 dictionary\n"
            "  --raw             write uncompressed index and chunks (debug mode)\n"
            "  --stats           print converter statistics\n",
            prog);
    exit(1);
}

int main(int argc, char **argv)
{
    const char *version = "5.0-beta";
    int chunk_target = 4096;
    bool use_prefix = true;
    bool raw_mode = false;
    bool stats = false;
    const char *input_path = NULL, *output_path = NULL;

    for (int i = 1; i < argc; i++) {
        const char *a = argv[i];
        if (strcmp(a, "--chunk-size") == 0 && i + 1 < argc) {
            chunk_target = atoi(argv[++i]);
            if (chunk_target < 64) {
                fprintf(stderr, "mkfbh: chunk size too small\n");
                return 1;
            }
            if (chunk_target > FBH_MAX_CHUNK_RAW) {
                fprintf(stderr, "mkfbh: chunk size too large\n");
                return 1;
            }
        } else if (strcmp(a, "--version") == 0 && i + 1 < argc) {
            version = argv[++i];
        } else if (strcmp(a, "--no-prefix") == 0) {
            use_prefix = false;
        } else if (strcmp(a, "--raw") == 0) {
            raw_mode = true;
        } else if (strcmp(a, "--stats") == 0) {
            stats = true;
        } else if (a[0] == '-') {
            usage(argv[0]);
        } else if (!input_path) {
            input_path = a;
        } else if (!output_path) {
            output_path = a;
        } else {
            usage(argv[0]);
        }
    }
    if (!input_path || !output_path)
        usage(argv[0]);

    Pages pages;
    Aliases aliases;
    pages_init(&pages);
    aliases_init(&aliases);
    parse_manual(input_path, version, &pages, &aliases);
    insert_generated_pages(&pages, &aliases);

    qsort(aliases.v, (size_t)aliases.n, sizeof(Alias), alias_cmp);

    /* Render manual pages, then build the generated index pages. */
    for (int i = 2; i < pages.n; i++)
        render_page(&pages.v[i], i, &aliases);
    generate_contents_page(&pages);
    generate_keywords_page(&pages, &aliases);
    append_section_links(&pages);

    int max_raw = 0;
    int chunk_count = group_chunks(&pages, chunk_target, &max_raw);
    if (chunk_count < 0)
        return 1;

    StringPool sp;
    build_strings(&pages, &aliases, &sp);

    if (pages.n > FBH_MAX_PAGE_COUNT || aliases.n > FBH_MAX_ALIAS_COUNT ||
        chunk_count > FBH_MAX_CHUNK_COUNT) {
        fprintf(stderr, "mkfbh: manual exceeds FBH3 count limits\n");
        return 1;
    }

    /* Fixed decompressed index tail layout:
       chunk table | page table | alias table | string pool. */
    size_t page_table_off = (size_t)chunk_count * FBH_CHUNK_SIZE;
    size_t alias_table_off = page_table_off + (size_t)pages.n * FBH_PAGE_SIZE;
    size_t string_off = alias_table_off + (size_t)aliases.n * FBH_ALIAS_SIZE;
    size_t index_size = string_off + sp.strings.len;
    if (index_size < string_off || index_size > 65535) {
        fprintf(stderr, "mkfbh: generated index exceeds 64 KB format limit\n");
        return 1;
    }

    Buf tail;
    buf_init(&tail);
    buf_reserve(&tail, index_size);
    memset(tail.data, 0, index_size);
    tail.len = index_size;

    for (int i = 0; i < pages.n; i++) {
        Page *pg = &pages.v[i];
        uint8_t *rec = (uint8_t *)tail.data + page_table_off + i * FBH_PAGE_SIZE;
        fbh_wr16(rec + FBH_PAGE_TITLE_OFF, sp.page_title_off[i]);
        rec[FBH_PAGE_PARENT] = pg->parent < 0 ? FBH_NO_PAGE : (uint8_t)pg->parent;
        uint8_t chunk_byte = pg->chunk < 0 ? FBH_PAGE_NO_CHUNK : (uint8_t)pg->chunk;
        rec[FBH_PAGE_CHUNK] = chunk_byte;
        fbh_wr16(rec + FBH_PAGE_OFFSET, (uint16_t)pg->offset);
        /* Bytes at FBH_PAGE_RESERVED remain zero. */
    }
    for (int i = 0; i < aliases.n; i++) {
        uint8_t *rec = (uint8_t *)tail.data + alias_table_off + i * FBH_ALIAS_SIZE;
        fbh_wr16(rec + FBH_ALIAS_KEY_OFF, sp.alias_key_off[i]);
        fbh_wr16(rec + FBH_ALIAS_PAGE, (uint16_t)aliases.v[i].page);
    }
    memcpy(tail.data + string_off, sp.strings.data, sp.strings.len);

    /* Build raw chunk buffers and compress them using the page/alias/string
       tables as the dictionary prefix (the chunk table is excluded). */
    Buf *raw_chunks = xmalloc((size_t)chunk_count * sizeof(Buf));
    for (int c = 0; c < chunk_count; c++)
        buf_init(&raw_chunks[c]);
    int *raw_len = calloc((size_t)chunk_count, sizeof(int));
    for (int i = 0; i < pages.n; i++) {
        Page *pg = &pages.v[i];
        if (pg->chunk >= 0) {
            int end = pg->offset + (int)pg->display.len + 1;
            if (end > raw_len[pg->chunk])
                raw_len[pg->chunk] = end;
        }
    }
    for (int c = 0; c < chunk_count; c++) {
        buf_reserve(&raw_chunks[c], (size_t)raw_len[c]);
        raw_chunks[c].len = (size_t)raw_len[c];
        memset(raw_chunks[c].data, 0, (size_t)raw_len[c]);
    }
    for (int i = 0; i < pages.n; i++) {
        Page *pg = &pages.v[i];
        if (pg->chunk >= 0) {
            char *dst = raw_chunks[pg->chunk].data + pg->offset;
            memcpy(dst, pg->display.data, pg->display.len);
            dst[pg->display.len] = 0;
        }
    }

    Buf compressed_data;
    buf_init(&compressed_data);

    bool failed = false;
    size_t dict_len = index_size - page_table_off;
    for (int c = 0; c < chunk_count && !failed; c++) {
        uint8_t *comp = NULL;
        size_t comp_len = 0;
        if (raw_mode) {
            comp = (uint8_t *)raw_chunks[c].data;
            comp_len = raw_chunks[c].len;
        } else {
            size_t plen = use_prefix ? dict_len : 0;
            const void *pd = use_prefix ? tail.data + page_table_off : NULL;
            comp = compress_buffer(pd, plen, raw_chunks[c].data, raw_chunks[c].len,
                                   &comp_len);
            if (!comp) {
                failed = true;
                break;
            }
        }
        if (compressed_data.len + comp_len > 65535) {
            fprintf(stderr, "mkfbh: output exceeds 64 KB format limit\n");
            if (!raw_mode)
                free(comp);
            failed = true;
            break;
        }
        uint16_t off = (uint16_t)(compressed_data.len);
        buf_putn(&compressed_data, comp, comp_len);
        uint8_t *rec = (uint8_t *)tail.data + (size_t)c * FBH_CHUNK_SIZE;
        fbh_wr16(rec + FBH_CHUNK_DATA_OFF, off);
        fbh_wr16(rec + FBH_CHUNK_LENGTH, (uint16_t)comp_len);
        if (!raw_mode)
            free(comp);
    }
    if (failed)
        return 1;

    size_t index_comp_len = 0;
    uint8_t *index_comp;
    if (raw_mode) {
        index_comp = (uint8_t *)tail.data;
        index_comp_len = tail.len;
    } else {
        index_comp = compress_buffer(NULL, 0, tail.data, tail.len, &index_comp_len);
    }
    if (!index_comp)
        return 1;

    size_t data_off = FBH_HEADER_SIZE + index_comp_len;
    if (data_off > 65535 || data_off + compressed_data.len > 65535) {
        fprintf(stderr, "mkfbh: output exceeds 64 KB format limit\n");
        if (!raw_mode)
            free(index_comp);
        return 1;
    }

    uint8_t hdr[FBH_HEADER_SIZE];
    memset(hdr, 0, sizeof(hdr));
    memcpy(hdr + FBH_OFF_MAGIC, FBH_MAGIC, 4);
    hdr[FBH_OFF_FLAGS] = raw_mode ? FBH_FLAG_RAW_CHUNKS : 0;
    hdr[FBH_OFF_PAGE_COUNT] = (uint8_t)pages.n;
    hdr[FBH_OFF_ALIAS_COUNT] = (uint8_t)aliases.n;
    hdr[FBH_OFF_CHUNK_COUNT] = (uint8_t)chunk_count;
    fbh_wr16(hdr + FBH_OFF_INDEX_SIZE, (uint16_t)tail.len);
    fbh_wr16(hdr + FBH_OFF_DATA_OFFSET, (uint16_t)data_off);

    FILE *out = fopen(output_path, "wb");
    if (!out) {
        fprintf(stderr, "mkfbh: cannot create '%s': %s\n", output_path, strerror(errno));
        if (!raw_mode)
            free(index_comp);
        return 1;
    }
    write_all(out, hdr, FBH_HEADER_SIZE);
    write_all(out, index_comp, index_comp_len);
    write_all(out, compressed_data.data, compressed_data.len);
    long file_size = ftell(out);
    fclose(out);

    if (stats) {
        fprintf(stderr,
                "FBH3: %d pages, %d aliases, %d chunks, max raw %d, "
                "index %zu (%zu stored), data %zu, total %ld\n",
                pages.n, aliases.n, chunk_count, max_raw, index_size,
                index_comp_len, compressed_data.len, file_size);
        size_t raw_total = 0;
        for (int c = 0; c < chunk_count; c++)
            raw_total += raw_chunks[c].len;
        fprintf(stderr, "raw chunk bytes %zu, compressed chunks %zu\n",
                raw_total, compressed_data.len);
    }

    if (!raw_mode)
        free(index_comp);
    buf_free(&compressed_data);
    for (int c = 0; c < chunk_count; c++)
        buf_free(&raw_chunks[c]);
    free(raw_chunks);
    free(raw_len);
    buf_free(&tail);
    free_strings(&sp);
    aliases_free(&aliases);
    pages_free(&pages);
    return 0;
}
