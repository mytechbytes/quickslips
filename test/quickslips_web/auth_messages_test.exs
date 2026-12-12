defmodule QuickSlipsWeb.AuthMessagesTest do
  use QuickSlipsWeb.ConnCase, async: true

  alias QuickSlipsWeb.AuthMessages

  describe "localize/1" do
    test "gives the message Dwarpal puts in the flash in English, in the language of the page" do
      assert AuthMessages.localize("You must log in to access this page.") ==
               "You must log in to access this page."

      Gettext.with_locale(QuickSlipsWeb.Gettext, "es", fn ->
        assert AuthMessages.localize("You must log in to access this page.") ==
                 "Debes iniciar sesión para acceder a esta página."
      end)
    end

    test "leaves every other message as it is" do
      assert AuthMessages.localize("Something else.") == "Something else."
      assert AuthMessages.localize(nil) == nil
    end
  end

  describe "the flash of a page that needs a log-in" do
    test "is in the language of the visitor, on the log-in page, for a plain request", %{
      conn: conn
    } do
      conn = conn |> get(~p"/es-es") |> recycle() |> get(~p"/dashboard")
      assert redirected_to(conn) == ~p"/users/log-in"

      html = conn |> recycle() |> get(~p"/users/log-in") |> html_response(200)

      assert html =~ "Debes iniciar sesión para acceder a esta página."
      refute html =~ "You must log in to access this page."
    end
  end
end
