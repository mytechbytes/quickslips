defmodule QuickSlipsWeb.UserLive.AuthFormsA11yTest do
  @moduledoc """
  A look at the forms of the pages that were added with the password reset, the resend of the confirmation and the devices
  page, the way a screen reader meets them: every field has a label, a field that is wrong says so and points at its
  message, the help text is tied to its field, every form can be found by its id and has a button that sends it, and
  every page has one main heading. (The forms are made by `<.input>`, which does the tying; this keeps a page from
  being written around it.)
  """
  use QuickSlipsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuickSlips.AccountsFixtures

  alias Dwarpal.Accounts

  defp doc(html), do: LazyHTML.from_fragment(html)

  defp attr(node, name), do: node |> LazyHTML.attribute(name) |> List.first()

  defp inputs(html, form_selector) do
    html
    |> doc()
    |> LazyHTML.query(
      "#{form_selector} input:not([type=hidden]), #{form_selector} select, #{form_selector} textarea"
    )
    |> Enum.to_list()
  end

  # Every visible field of the form has an id, and a label that names it (`label[for]`, or a label around it).
  defp assert_labelled(html, form_selector) do
    document = doc(html)
    fields = inputs(html, form_selector)
    assert fields != [], "no fields in #{form_selector}"

    for field <- fields do
      id = attr(field, "id")
      assert id, "a field of #{form_selector} has no id"

      labelled_by_for = document |> LazyHTML.query("label[for='#{id}']") |> Enum.count()
      labelled_by_wrapping = document |> LazyHTML.query("label:has(##{id})") |> Enum.count()

      assert labelled_by_for + labelled_by_wrapping >= 1,
             "the field ##{id} of #{form_selector} has no label"
    end
  end

  defp assert_one_heading(html) do
    assert html |> doc() |> LazyHTML.query("h1") |> Enum.count() == 1
  end

  defp assert_form_can_be_sent(html, form_selector) do
    document = doc(html)
    assert document |> LazyHTML.query(form_selector) |> Enum.count() == 1

    assert document
           |> LazyHTML.query("#{form_selector} button:not([type=button])")
           |> Enum.count() >= 1
  end

  # A field that is wrong says so, and its `aria-describedby` points at a message that is on the page and says what is wrong.
  defp assert_error_tied_to_field(html, field_id, message) do
    document = doc(html)
    [field] = document |> LazyHTML.query("##{field_id}") |> Enum.to_list()

    assert attr(field, "aria-invalid") == "true"
    described_by = attr(field, "aria-describedby")
    assert described_by, "##{field_id} is invalid but points at no message"

    texts =
      for id <- String.split(described_by),
          do: document |> LazyHTML.query("##{id}") |> LazyHTML.text()

    assert Enum.any?(texts, &(&1 =~ message)),
           "##{field_id} points at #{inspect(texts)}, not at #{inspect(message)}"
  end

  describe "the forgotten-password page" do
    test "has a labelled field, a form that can be sent and one main heading", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/reset-password")

      assert_labelled(html, "#reset_password_form")
      assert_form_can_be_sent(html, "#reset_password_form")
      assert_one_heading(html)
    end

    test "asks for an e-mail address with the right type and autofill hint", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/reset-password")
      [field] = inputs(html, "#reset_password_form")

      assert attr(field, "type") == "email"
      assert attr(field, "autocomplete") == "username"
      assert attr(field, "required")
    end
  end

  describe "the page that sets a new password" do
    setup do
      user = user_fixture()

      token =
        extract_user_token(fn url ->
          Accounts.deliver_user_reset_password_instructions(user, url)
        end)

      %{token: token}
    end

    test "has labelled fields, a form that can be sent and one main heading", %{
      conn: conn,
      token: token
    } do
      {:ok, _lv, html} = live(conn, ~p"/users/reset-password/#{token}")

      assert_labelled(html, "#reset_password_form")
      assert_form_can_be_sent(html, "#reset_password_form")
      assert_one_heading(html)
    end

    test "the fields hide what is typed, and say they hold a new password", %{
      conn: conn,
      token: token
    } do
      {:ok, _lv, html} = live(conn, ~p"/users/reset-password/#{token}")

      for field <- inputs(html, "#reset_password_form") do
        assert attr(field, "type") == "password"
        assert attr(field, "autocomplete") == "new-password"
      end
    end

    test "the help text of the password is tied to the field", %{conn: conn, token: token} do
      {:ok, _lv, html} = live(conn, ~p"/users/reset-password/#{token}")
      [password | _] = inputs(html, "#reset_password_form")

      help_id = attr(password, "aria-describedby")
      assert help_id

      assert html |> doc() |> LazyHTML.query("##{help_id}") |> LazyHTML.text() =~
               "At least 8 characters"
    end

    test "a wrong password is marked invalid and tied to its message", %{conn: conn, token: token} do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      html =
        lv
        |> form("#reset_password_form",
          user: %{password: "short", password_confirmation: "short"}
        )
        |> render_submit()

      assert_error_tied_to_field(html, "user_password", "should be at least 8 character(s)")
    end

    test "a confirmation that does not match is marked invalid and tied to its message", %{
      conn: conn,
      token: token
    } do
      {:ok, lv, _html} = live(conn, ~p"/users/reset-password/#{token}")

      html =
        lv
        |> form("#reset_password_form",
          user: %{password: "a long enough password", password_confirmation: "something else"}
        )
        |> render_submit()

      assert_error_tied_to_field(html, "user_password_confirmation", "does not match password")
    end
  end

  describe "the resend-confirmation page" do
    test "has a labelled field, a form that can be sent and one main heading", %{conn: conn} do
      {:ok, _lv, html} = live(conn, ~p"/users/confirm")

      assert_labelled(html, "#resend_confirmation_form")
      assert_form_can_be_sent(html, "#resend_confirmation_form")
      assert_one_heading(html)
    end
  end

  describe "the devices page" do
    test "has one main heading, a list, and a name for every button", %{conn: conn} do
      user = user_fixture()

      Accounts.generate_user_session_token(user,
        user_agent: "Mozilla/5.0 (X11; Linux x86_64; rv:121.0) Firefox/121.0"
      )

      {:ok, _lv, html} = conn |> log_in_user(user) |> live(~p"/users/sessions")
      document = doc(html)

      assert_one_heading(html)
      assert document |> LazyHTML.query("ul#sessions") |> Enum.count() == 1

      for button <- LazyHTML.query(document, "#sessions button") do
        name = attr(button, "aria-label") || LazyHTML.text(button)
        assert String.trim(name) != ""
        # The name says which device it is for, because there is one such button for each device
        assert name =~ "Firefox on Linux"
      end
    end

    test "the button that logs out of the others has a visible name", %{conn: conn} do
      user = user_fixture()
      Accounts.generate_user_session_token(user)

      {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/sessions")

      assert lv |> element("#revoke_others") |> render() =~ "Log out of all other devices"
    end
  end

  describe "the links to the new pages" do
    test "the log-in page has a link to the forgotten-password page with words for a name", %{
      conn: conn
    } do
      {:ok, _lv, html} = live(conn, ~p"/users/log-in")
      [link] = html |> doc() |> LazyHTML.query("a#forgot-password-link") |> Enum.to_list()

      assert attr(link, "href") == "/users/reset-password"
      assert LazyHTML.text(link) =~ "Forgot your password?"
    end
  end
end
