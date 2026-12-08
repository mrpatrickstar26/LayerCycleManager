;;; ============================================================================
;;; lcm_excel.lsp Ч экспорт ведомости отклонений (LCMDEV) в книгу Excel
;;;  оманда: LCMEXPORT. ƒиалог: lcm_export_dlg в lcm_ui.dcl.
;;; “ребует установленный Microsoft Excel (полный AutoCAD, не LT).
;;;
;;; Ћогика повтор€ет Python-скрипт tools/lcm_table_to_xlsx.py:
;;;   * данные берутс€ из таблицы ACAD_TABLE на слое LCM_¬≈ƒќћќ—“№;
;;;   * новый блок ставитс€ вправо, шагом 4 столбца (A:D, E:H, I:L, ...);
;;;   * шапка: Ђє маркиї A1:A3, Ђ—мещение по x и y (мм)ї B1:D1,
;;;     подпись цикла B2:D2, строка 3 Ч имена столбцов из таблицы чертежа;
;;;   * dX/dY форматом 0.0, D Ч формулой =((x)^2+(y)^2)^0.5 форматом 0;
;;;   * прочерк Ђ-ї у марок без стрелки переноситс€ как есть.
;;; ============================================================================

(vl-load-com)

;;; --------------------------------------------------------------- служебное
(defun lcm:xl-msg (text)
  (princ (strcat "\nLCM: " text))
  (princ)
)

;;; Ќомер из текста €чейки: nil дл€ пустого и дл€ прочерка Ђ-ї.
(defun lcm:xl-num (text / s v)
  (if (and text (/= text "") (/= text "-") (/= text " "))
    (progn
      (setq s (vl-string-translate "," "." text))
      (setq v (distof s 2))
      (if v v nil)
    )
  )
)

;;; »м€ столбца Excel по номеру: 1 -> A, 27 -> AA.
(defun lcm:xl-col-letter (n / s m)
  (setq s "")
  (while (> n 0)
    (setq m (rem (1- n) 26))
    (setq s (strcat (chr (+ 65 m)) s))
    (setq n (/ (1- n) 26))
  )
  s
)

;;; ------------------------------------------------------------ таблица DWG
;;; —трока в журнал %TEMP%\lcm_xlsx.log (дл€ разбора, что выбрано в диалоге).
(defun lcm:xl-log (text / f)
  (setq f (open (strcat (getenv "TEMP") "\\lcm_xlsx.log") "a"))
  (if f (progn (write-line text f) (close f)))
)

;;; “очка из того, что вернул vla-getboundingbox: вариант или safearray.
(defun lcm:xl-point (v)
  (cond
    ((= (type v) 'VARIANT) (vlax-safearray->list (vlax-variant-value v)))
    ((= (type v) 'SAFEARRAY) (vlax-safearray->list v))
    (T nil)
  )
)

;;; —ама€ права€ таблица на слое ведомости (последн€€ построенна€).
(defun lcm:xl-table-pick (/ ss i ent obj mn mx x best best-x)
  (setq ss (ssget "_X" '((0 . "ACAD_TABLE") (8 . "LCM_¬≈ƒќћќ—“№"))))
  (if ss
    (progn
      (setq i 0)
      (while (< i (sslength ss))
        (setq ent (ssname ss i))
        (setq obj (vlax-ename->vla-object ent))
        (if (not (vl-catch-all-error-p
                   (vl-catch-all-apply 'vla-getboundingbox (list obj 'mn 'mx))))
          (progn
            (setq mn (lcm:xl-point mn))
            (if mn
              (progn
                (setq x (car mn))
                (if (or (null best-x) (> x best-x))
                  (setq best-x x best ent)
                )
              )
            )
          )
        )
        (setq i (1+ i))
      )
      best
    )
  )
)

(defun lcm:xl-cell-text (tbl row col / res)
  (setq res (vl-catch-all-apply 'vlax-invoke (list tbl 'GetText row col)))
  (if (vl-catch-all-error-p res) "" (if res res ""))
)

;;; —писок: (марки-шапка  заголовок  подпись цикла  h1 h2 h3  строки),
;;; строки Ч список (марка dX dY), где числа или nil (прочерк).
(defun lcm:xl-read-table (ent / obj rows cols r mark x y data rows-list)
  (setq obj (vlax-ename->vla-object ent))
  (setq rows (vlax-get obj 'Rows))
  (setq cols (vlax-get obj 'Columns))
  (if (or (null rows) (null cols) (< cols 4) (< rows 4))
    (progn
      (lcm:xl-msg "таблица ведомости неполна€: нужно не меньше 4 столбцов и 4 строк")
      nil
    )
    (progn
      (setq rows-list (list))
      (setq r 3)
      (while (< r rows)
        (setq mark (lcm:xl-cell-text obj r 0))
        (if (/= mark "")
          (progn
            (setq x (lcm:xl-num (lcm:xl-cell-text obj r 1)))
            (setq y (lcm:xl-num (lcm:xl-cell-text obj r 2)))
            (setq rows-list (cons (list mark x y) rows-list))
          )
        )
        (setq r (1+ r))
      )
      (setq data (list
        (lcm:xl-cell-text obj 1 0)      ; Ђє маркиї
        (lcm:xl-cell-text obj 0 0)      ; Ђ—мещение по x и y (мм)ї
        (lcm:xl-cell-text obj 1 1)      ; Ђ÷икл 0 08.10.2026ї
        (lcm:xl-cell-text obj 2 1)      ; SdX
        (lcm:xl-cell-text obj 2 2)      ; SdY
        (lcm:xl-cell-text obj 2 3)      ; D
        (reverse rows-list)
      ))
      data
    )
  )
)

;;; ------------------------------------------------------------ диалог пути
(defun lcm:xl-browse (/ p)
  (setq p (getfiled " нига Excel дл€ ведомости" (get_tile "xlsx_path") "xlsx" 0))
  (if p (set_tile "xlsx_path" p))
)

(defun lcm:xl-path-dialog (default / dcl result path)
  (setq dcl (load_dialog "lcm_ui.dcl"))
  (if (not dcl)
    (progn (lcm:xl-msg "не найден файл диалогов lcm_ui.dcl") nil)
    (if (not (new_dialog "lcm_export_dlg" dcl))
      (progn
        (unload_dialog dcl)
        (lcm:xl-msg "не найден диалог lcm_export_dlg Ч обновите lcm_ui.dcl")
        nil
      )
      (progn
        (set_tile "xlsx_path" (if default default ""))
        (action_tile "browse" "(lcm:xl-browse)")
        (action_tile "accept"
          "(progn (setq lcm:xl-dlg-path (get_tile \"xlsx_path\")) (done_dialog 1))")
        (action_tile "cancel" "(done_dialog 0)")
        (setq result (start_dialog))
        (unload_dialog dcl)
        (if (= result 1) lcm:xl-dlg-path nil)
      )
    )
  )
)

;;; ƒописать .xlsx, если расширение не указано.
;;; strcase в AutoLISP делает буквы ЅќЋ№Ў»ћ», поэтому сравниваем с .XLSX
(defun lcm:xl-normalize-path (path / p tail)
  (setq p (vl-string-trim " \t" path))
  (setq tail (strcase (substr p (max 1 (- (strlen p) 4)))))
  (if (= tail ".XLSX")
    p
    (strcat p ".xlsx")
  )
)

;;; --------------------------------------------------------------- Excel COM
(defun lcm:xl-app ()
  (setq lcm:xl-app-obj
    (vl-catch-all-apply 'vlax-get-or-create-object '("Excel.Application")))
  (if (vl-catch-all-error-p lcm:xl-app-obj)
    (progn (setq lcm:xl-app-obj nil) nil)
    lcm:xl-app-obj
  )
)

(defun lcm:xl-release (obj)
  (if (and obj (not (vl-catch-all-error-p
                      (vl-catch-all-apply 'vlax-object-released-p (list obj))))
           (not (vlax-object-released-p obj)))
    (vl-catch-all-apply 'vlax-release-object (list obj))
  )
)

(defun lcm:xl-book (app path / books b found)
  (setq books (vlax-get app 'Workbooks))
  (lcm:xl-log (strcat "path=" path " | findfile=" (if (findfile path) (findfile path) "NIL")))
  (vlax-for b books
    (if (and (not found)
             (not (vl-catch-all-error-p
                    (vl-catch-all-apply 'vlax-get (list b 'FullName))))
             (equal (strcase (vlax-get b 'FullName)) (strcase path)))
      (setq found b)
    )
  )
  (cond
    (found
      (lcm:xl-log "  -> уже открыта в Excel")
      found)
    ((findfile path)
      (lcm:xl-log "  -> открываем существующую")
      (setq wb (vlax-invoke books 'Open path))
      (lcm:xl-log (strcat "  -> открыта: "
                          (vl-catch-all-apply 'vlax-get (list wb 'FullName))))
      wb)
    (t
      (lcm:xl-log "  -> файла нет, нова€ книга не создаЄтс€")
      (vl-exit-with-error (strcat "файл не найден: " path " Ч выберите существующую книгу")))
  )
)

(defun lcm:xl-cell (sheet row col)
  (lcm:xl-unwrap (vlax-get-property (vlax-get sheet 'Cells) 'Item row col))
)

(defun lcm:xl-empty-p (cell / v)
  (setq v (lcm:xl-unwrap (vl-catch-all-apply 'vlax-get (list cell 'Text))))
  (if (vl-catch-all-error-p v)
    T
    (or (null v) (equal v "") (equal v " "))
  )
)

(defun lcm:xl-set (cell value)
  (if value (vlax-put cell 'Value value))
)

;;; ѕервые 4 подр€д пустых столбца (строки 1Ц3), шагом 4 от A Ч как в скилле.
(defun lcm:xl-slot (sheet / start free r col limit)
  (setq start 1 limit 400 free nil)
  (while (and (<= start limit) (not free))
    (setq free T r 1)
    (while (and free (<= r 3))
      (setq col start)
      (while (and free (< col (+ start 4)))
        (if (not (lcm:xl-empty-p (lcm:xl-cell sheet r col)))
          (setq free nil))
        (setq col (1+ col)))
      (setq r (1+ r)))
    (if (not free) (setq start (+ start 4)))
  )
  (if free start nil)
)

(defun lcm:xl-range (sheet r1 c1 r2 c2 / a b)
  (setq a (strcat (lcm:xl-col-letter c1) (itoa r1)))
  (setq b (strcat (lcm:xl-col-letter c2) (itoa r2)))
  (lcm:xl-unwrap (vlax-get-property sheet 'Range (strcat a ":" b)))
)

(defun lcm:xl-merge (sheet r1 c1 r2 c2 / rng)
  (setq rng (lcm:xl-range sheet r1 c1 r2 c2))
  (vl-catch-all-apply 'vlax-invoke (list rng 'UnMerge))
  (vl-catch-all-apply 'vlax-invoke (list rng 'Merge))
)

;;; –азвернуть variant в значение (свойства Excel иногда приход€т обЄрнутыми).
(defun lcm:xl-unwrap (v)
  (if (= (type v) 'VARIANT)
    (vl-catch-all-apply 'vlax-variant-value (list v))
    v)
)

;;; ‘ормат числа: сначала обычный NumberFormat, при отказе Ч локальный
;;; (на русской Windows Excel принимает только NumberFormatLocal с зап€той).
(defun lcm:xl-numfmt (rng fmt local / r)
  (setq r (vl-catch-all-apply 'vlax-put (list rng 'NumberFormat fmt)))
  (if (vl-catch-all-error-p r)
    (vl-catch-all-apply 'vlax-put (list rng 'NumberFormatLocal local))
    r)
)

;;; “екст €чейки Excel (пуста€ строка, если пусто или ошибка).
(defun lcm:xl-text-of (sheet row col / v)
  (setq v (vl-catch-all-apply 'vlax-get (list (lcm:xl-cell sheet row col) 'Text)))
  (if (or (vl-catch-all-error-p v) (null v))
    ""
    (lcm:xl-unwrap v)
  )
)

;;; ”брать escape-коды AutoCAD (\U+03A3 -> ничего) Ч запасной путь дл€ пустой книги.
(defun lcm:xl-plain (s / p)
  (setq s (vl-string-subst "Sum" "\U+03A3\U+0394" s))
  (while (setq p (vl-string-search "\U+" s))
    (setq s (strcat (substr s 1 p) (substr s (+ p 8))))
  )
  s
)

;;; —н€ть объединение (не ошибка, если его не было).
(defun lcm:xl-unmerge (sheet r1 c1 r2 c2 / rng)
  (setq rng (lcm:xl-range sheet r1 c1 r2 c2))
  (vl-catch-all-apply 'vlax-invoke (list rng 'UnMerge))
)

;;; --------------------------------------------------------------- экспорт
(defun lcm:xl-export-inner (path data / app books wb sheet start letters fnt
                                     rows n row rec mark mark-num x y rng brd
                                     h-marks h-title h1 h2 h3 e-marks e-title e1 e2 e3)
  (setq app (lcm:xl-app))
  (if (not app)
    (vl-exit-with-error "не удалось запустить Excel Ч проверьте, что он установлен")
  )
  (vlax-put app 'ScreenUpdating :vlax-false)
  (vlax-put app 'DisplayAlerts :vlax-false)
  (setq wb (lcm:xl-book app path))
  (vlax-put app 'Visible :vlax-true)
  (setq sheet (vlax-get wb 'ActiveSheet))
  (setq start (lcm:xl-slot sheet))
  (if (not start)
    (vl-exit-with-error "в книге нет свободного места справа Ч освободите столбцы")
  )
  (setq letters (mapcar 'lcm:xl-col-letter
                        (list start (1+ start) (+ start 2) (+ start 3))))
  (setq rows (nth 6 data))
  (setq n (length rows))

  ;; шапка: если в книге есть первый блок Ч копируем подписи из него.
  ;; „ерез AutoLISP греческие буквы не проход€т (строки в ANSI), а Copy
  ;; переносит их как есть, вместе с оформлением.
  (if (> start 1)
    (progn
      ;; в готовых книгах пустые блоки уже объединены Ч снимаем, иначе Copy не сработает
      (lcm:xl-unmerge sheet 1 start 3 start)
      (lcm:xl-unmerge sheet 1 (1+ start) 1 (+ start 3))
      (lcm:xl-unmerge sheet 2 (1+ start) 2 (+ start 3))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-cell sheet 1 1) 'Copy (lcm:xl-cell sheet 1 start)))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-cell sheet 1 2) 'Copy (lcm:xl-cell sheet 1 (1+ start))))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-cell sheet 3 2) 'Copy (lcm:xl-cell sheet 3 (1+ start))))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-cell sheet 3 3) 'Copy (lcm:xl-cell sheet 3 (+ start 2))))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-cell sheet 3 4) 'Copy (lcm:xl-cell sheet 3 (+ start 3))))
    )
    (progn
      (lcm:xl-set (lcm:xl-cell sheet 1 start) (lcm:xl-plain (nth 0 data)))
      (lcm:xl-set (lcm:xl-cell sheet 1 (1+ start)) (lcm:xl-plain (nth 1 data)))
      (lcm:xl-set (lcm:xl-cell sheet 3 (1+ start)) (lcm:xl-plain (nth 3 data)))
      (lcm:xl-set (lcm:xl-cell sheet 3 (+ start 2)) (lcm:xl-plain (nth 4 data)))
      (lcm:xl-set (lcm:xl-cell sheet 3 (+ start 3)) (lcm:xl-plain (nth 5 data)))
    )
  )
  ;; подпись цикла Ч кириллица, проходит как есть
  (lcm:xl-set (lcm:xl-cell sheet 2 (1+ start)) (nth 2 data))

  ;; объединени€ как в готовых блоках книги
  (lcm:xl-merge sheet 1 start 3 start)
  (lcm:xl-merge sheet 1 (1+ start) 1 (+ start 3))
  (lcm:xl-merge sheet 2 (1+ start) 2 (+ start 3))

  ;; данные
  (setq row 4)
  (foreach rec rows
    (setq mark (nth 0 rec) x (nth 1 rec) y (nth 2 rec))
    (setq mark-num (lcm:xl-num mark))
    (lcm:xl-set (lcm:xl-cell sheet row start) (if mark-num mark-num mark))
    (lcm:xl-set (lcm:xl-cell sheet row (1+ start)) (if x x "-"))
    (lcm:xl-set (lcm:xl-cell sheet row (+ start 2)) (if y y "-"))
    (if (and x y)
      (lcm:xl-set (lcm:xl-cell sheet row (+ start 3))
        (strcat "=(" (nth 1 letters) (itoa row) "^2+"
                (nth 2 letters) (itoa row) "^2)^(1/2)"))
      (lcm:xl-set (lcm:xl-cell sheet row (+ start 3)) "-")
    )
    (setq row (1+ row))
  )

  ;; оформление: шапка жирна€, по центру, тонкие рамки
  (setq rng (lcm:xl-range sheet 1 start 3 (+ start 3)))
  (setq fnt (vlax-get rng 'Font))
  (vlax-put fnt 'Name "Times New Roman")
  (vlax-put fnt 'Size 10)
  (vlax-put fnt 'Bold :vlax-true)
  (vlax-put rng 'HorizontalAlignment -4108)
  (vlax-put rng 'VerticalAlignment -4108)
  (setq brd (vlax-get rng 'Borders))
  (vlax-put brd 'LineStyle 1)
  (vlax-put brd 'Weight 2)

  (if (> n 0)
    (progn
      ;; оформление данных берЄм из первого блока: марки Ч из A4,
      ;; числа Ч из B4 (шрифт, рамки, выравнивание). —войства Font
      ;; через ActiveX из AutoLISP не примен€ютс€, а Copy + PasteSpecial
      ;; форматов работает.
      (vl-catch-all-apply 'vlax-invoke (list (lcm:xl-cell sheet 4 1) 'Copy))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-range sheet 4 start (+ 3 n) start) 'PasteSpecial -4122))
      (vl-catch-all-apply 'vlax-invoke (list (lcm:xl-cell sheet 4 2) 'Copy))
      (vl-catch-all-apply 'vlax-invoke
        (list (lcm:xl-range sheet 4 (1+ start) (+ 3 n) (+ start 3)) 'PasteSpecial -4122))
      (vl-catch-all-apply 'vlax-put (list app 'CutCopyMode :vlax-false))
      ;; форматы чисел
      (lcm:xl-numfmt (lcm:xl-range sheet 4 (1+ start) (+ 3 n) (+ start 2)) "0.0" "0,0")
      (lcm:xl-numfmt (lcm:xl-range sheet 4 (+ start 3) (+ 3 n) (+ start 3)) "0" "0")
    )
  )

  ;; ширины как в первом блоке
  (foreach col letters
    (vlax-put (vlax-get-property sheet 'Range (strcat col ":" col)) 'ColumnWidth 13.0)
  )

  (vlax-invoke wb 'Save)
  (vlax-put app 'ScreenUpdating :vlax-true)
  (vlax-put app 'DisplayAlerts :vlax-true)
  (list (strcat (car letters) "1:" (nth 3 letters) (itoa (+ 3 n))) start n)
)

(defun lcm:xl-export (path data / res)
  (setq res (vl-catch-all-apply 'lcm:xl-export-inner (list path data)))
  (if (vl-catch-all-error-p res)
    (progn
      ;; вернуть Excel в рабочее состо€ние, если сорвались на середине
      (if lcm:xl-app-obj
        (progn
          (vl-catch-all-apply 'vlax-put (list lcm:xl-app-obj 'ScreenUpdating :vlax-true))
          (vl-catch-all-apply 'vlax-put (list lcm:xl-app-obj 'DisplayAlerts :vlax-true))
        )
      )
      (lcm:xl-msg (strcat "ошибка экспорта: "
                          (if (vl-catch-all-error-message res)
                            (vl-catch-all-error-message res)
                            "не удалось выполнить запись в Excel")))
      nil)
    (progn
      (lcm:xl-msg (strcat "блок " (car res) " записан в " path))
      res)
  )
)

;;; ------------------------------------------------------------------ команда
(defun c:LCMEXPORT (/ tbl data path)
  (setq tbl (lcm:xl-table-pick))
  (if (not tbl)
    (lcm:xl-msg "ведомость не найдена на слое LCM_¬≈ƒќћќ—“№ Ч постройте еЄ: LCMDEV")
    (progn
      (setq data (lcm:xl-read-table tbl))
      (if (not data)
        (lcm:xl-msg "в ведомости нет строк")
        (progn
          (setq path (lcm:xl-path-dialog (lcm:config-get "last_xlsx_path")))
          (if (not path)
            (lcm:xl-msg "экспорт отменЄн")
            (progn
              (setq path (lcm:xl-normalize-path path))
              (lcm:config-set "last_xlsx_path" path)
              (lcm:config-save)
              (lcm:xl-export path data)
            )
          )
        )
      )
    )
  )
  (princ)
)

(princ "\nLCM: модуль экспорта в Excel загружен (LCMEXPORT)")
(princ)
