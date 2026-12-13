namespace DesktopSharks;

internal sealed class SettingsForm : Form
{
    private readonly SchoolConfiguration configuration;
    private readonly ComboBox view = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 116 };
    private readonly ComboBox scope = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 116 };
    private readonly TrackBar size = new() { TickStyle = TickStyle.None, AutoSize = false, Height = 25,
                                             Minimum = SchoolConfiguration.Smallest, Maximum = SchoolConfiguration.Largest,
                                             SmallChange = 1, LargeChange = 10, Dock = DockStyle.Top };
    private readonly CheckBox cursor = new() { Text = "鼠标靠近时避让", AutoSize = true };
    private readonly Label count = TextLabel("");
    private readonly Label percent = TextLabel("");
    private readonly Label wallpaper = TextLabel("正在读取壁纸");
    private readonly Label performance = TextLabel("等待桌面显示");
    private readonly Label refreshRate = TextLabel("");
    private readonly Label saveError = TextLabel("设置暂未保存");
    private readonly Label[] counts = new Label[4];
    private readonly Button[] plus = new Button[4];
    private readonly Button[] minus = new Button[4];
    private readonly Button random = new() { Text = "随机添加", Height = 32, Dock = DockStyle.Fill };
    private readonly Button pause = new() { Text = "暂停游动", AutoSize = true };
    private bool loading;

    public event Action? Changed;
    public event Action? PauseRequested;
    public event Action? QuitRequested;

    public SettingsForm(SchoolConfiguration configuration, Icon icon)
    {
        this.configuration = configuration;
        Text = "桌面鲨鱼设置";
        Icon = icon;
        ShowInTaskbar = true;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(380, 561);
        MinimumSize = new Size(310, 300);
        ForeColor = SystemColors.ControlText;
        BackColor = SystemColors.Control;

        view.Items.AddRange(["俯视", "侧视"]);
        scope.Items.Add("全部品种");
        foreach (var species in SharkSpecies.All) scope.Items.Add(species.Title());
        scope.SelectedIndex = 0;
        view.AccessibleName = "观察视角";
        scope.AccessibleName = "调整大小的品种";
        size.AccessibleName = "鲨鱼大小";

        var root = Stack(DockStyle.Fill);
        root.AutoSize = false;
        root.RowCount = 2;
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        Controls.Add(root);

        var viewport = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Margin = Padding.Empty };
        root.Controls.Add(viewport, 0, 0);
        var content = Stack(DockStyle.Top);
        content.Padding = new Padding(17, 12, 17, 12);
        viewport.Controls.Add(content);
        Add(content, Pair(TextLabel("观察视角"), view), 8);
        Add(content, Pair(TextLabel("鱼群"), count), 5);

        foreach (var species in SharkSpecies.All)
        {
            var index = (int)species;
            minus[index] = StepButton("−", "减少一条" + species.Title());
            plus[index] = StepButton("+", "增加一条" + species.Title());
            counts[index] = TextLabel("");
            counts[index].AutoSize = false;
            counts[index].Width = 27;
            counts[index].Height = 29;
            counts[index].TextAlign = ContentAlignment.MiddleCenter;
            var stepper = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = Padding.Empty };
            stepper.Controls.AddRange([minus[index], counts[index], plus[index]]);
            Add(content, Pair(TextLabel(species.Title()), stepper), 2);
            minus[index].Click += (_, _) => ChangeCount(species, -1);
            plus[index].Click += (_, _) => ChangeCount(species, 1);
        }

        Add(content, random, 10);
        Add(content, Pair(TextLabel("鲨鱼大小"), scope), 3);
        Add(content, size, 0);
        percent.Anchor = AnchorStyles.Right;
        Add(content, percent, 7);
        Add(content, cursor, 9);
        Add(content, Pair(TextLabel("壁纸取色"), wallpaper), 0);

        var footer = Stack(DockStyle.Fill);
        footer.Padding = new Padding(17, 7, 17, 10);
        root.Controls.Add(footer, 0, 1);
        Add(footer, Pair(performance, refreshRate), 5);
        var quit = new Button { Text = "退出鲨鱼", AutoSize = true };
        Add(footer, Pair(pause, quit), 0);
        saveError.Visible = false;
        Add(footer, saveError, 0);

        view.SelectedIndexChanged += (_, _) =>
        {
            if (loading || view.SelectedIndex < 0) return;
            configuration.Viewpoint = (Viewpoint)view.SelectedIndex;
            Changed?.Invoke();
        };
        scope.SelectedIndexChanged += (_, _) => LoadControls();
        size.ValueChanged += (_, _) =>
        {
            if (loading) return;
            if (scope.SelectedIndex == 0) Array.Fill(configuration.Sizes, size.Value);
            else configuration.Sizes[scope.SelectedIndex - 1] = size.Value;
            percent.Text = $"{size.Value}%";
            Changed?.Invoke();
        };
        cursor.CheckedChanged += (_, _) =>
        {
            if (loading) return;
            configuration.CursorAvoidance = cursor.Checked;
            Changed?.Invoke();
        };
        random.Click += (_, _) => ChangeCount(SharkSpecies.All[Random.Shared.Next(SharkSpecies.All.Length)], 1);
        pause.Click += (_, _) => PauseRequested?.Invoke();
        quit.Click += (_, _) => QuitRequested?.Invoke();
        FormClosing += (_, args) =>
        {
            if (args.CloseReason != CloseReason.UserClosing) return;
            args.Cancel = true;
            Hide();
        };
        LoadControls();
    }

    public void Open()
    {
        if (!Visible)
        {
            var available = Screen.FromPoint(Cursor.Position).WorkingArea;
            var width = Math.Min(Width, available.Width);
            var height = Math.Min(Height, available.Height);
            SetBounds(Math.Max(available.Left, available.Right - width - 12),
                      Math.Max(available.Top, available.Bottom - height - 12), width, height);
            Show();
        }
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        Activate();
    }

    public void Report(string animation, int? displayRate, string source, bool paused, bool saved)
    {
        performance.Text = animation;
        refreshRate.Text = displayRate is { } hz ? $"屏幕 {hz} Hz" : "";
        wallpaper.Text = source;
        pause.Text = paused ? "继续游动" : "暂停游动";
        saveError.Visible = !saved;
    }

    private void ChangeCount(Species species, int difference)
    {
        var index = (int)species;
        if ((difference < 0 && configuration.Counts[index] == 0)
            || (difference > 0 && configuration.Total >= SchoolConfiguration.Capacity)) return;
        configuration.Counts[index] += difference;
        LoadControls();
        Changed?.Invoke();
    }

    private void LoadControls()
    {
        loading = true;
        var total = configuration.Total;
        count.Text = $"{total} 条";
        view.SelectedIndex = (int)configuration.Viewpoint;
        cursor.Checked = configuration.CursorAvoidance;
        random.Enabled = total < SchoolConfiguration.Capacity;
        foreach (var species in SharkSpecies.All)
        {
            var index = (int)species;
            counts[index].Text = configuration.Counts[index].ToString();
            minus[index].Enabled = configuration.Counts[index] > 0;
            plus[index].Enabled = total < SchoolConfiguration.Capacity;
        }
        var allSpecies = scope.SelectedIndex <= 0;
        size.Value = allSpecies ? (int)configuration.Sizes.Average() : configuration.Sizes[scope.SelectedIndex - 1];
        percent.Text = allSpecies && configuration.Sizes.Distinct().Skip(1).Any() ? "混合" : $"{size.Value}%";
        loading = false;
    }

    private static Label TextLabel(string text) => new()
    {
        Text = text, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 3, 0, 3)
    };

    private static Button StepButton(string text, string description) => new()
    {
        Text = text, AccessibleName = description, Size = new Size(34, 28), Margin = new Padding(2)
    };

    private static TableLayoutPanel Stack(DockStyle dock) => new()
    {
        ColumnCount = 1, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink,
        Dock = dock, Margin = Padding.Empty
    };

    private static TableLayoutPanel Pair(Control left, Control right)
    {
        var pair = new TableLayoutPanel { ColumnCount = 2, AutoSize = true, Dock = DockStyle.Fill };
        pair.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        pair.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        right.Anchor = AnchorStyles.Right;
        pair.Controls.Add(left, 0, 0);
        pair.Controls.Add(right, 1, 0);
        return pair;
    }

    private static void Add(TableLayoutPanel table, Control item, int gap)
    {
        item.Margin = new Padding(0, 0, 0, gap);
        var row = table.RowCount++;
        table.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        table.Controls.Add(item, 0, row);
    }
}
